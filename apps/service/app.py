#!/usr/bin/env python3
"""Generic lab microservice.

One stock python image plus this single script backs users-api, orders-api,
worker and the cron job.  Everything the service does is driven by environment
variables, so a lab can turn a healthy pod into a specific failure mode by
patching env only -- no image rebuild, no registry.

Environment:
  SERVICE_NAME              logical name used in logs and responses
  PORT                      HTTP port (server mode), default 8080
  MODE                      server | worker | oneshot
  DEPENDENCIES              comma separated host:port list checked over TCP
  REQUIRED_ENV              comma separated env names; missing -> exit 1

Fault injection knobs (all default to healthy behaviour):
  STARTUP_DELAY_SECONDS     /startupz stays 503 for this long
  FAIL_AFTER_SECONDS        /healthz starts returning 500 after this long
  MEMORY_LEAK_MB_PER_SEC    allocate this much memory every second
  READY_REQUIRES_DEPS       false -> /ready ignores dependency state
"""
import json
import os
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def env(name, default=""):
    return os.environ.get(name, default)


def env_int(name, default):
    try:
        return int(env(name, str(default)))
    except ValueError:
        return default


def env_list(name):
    return [item.strip() for item in env(name).split(",") if item.strip()]


SERVICE = env("SERVICE_NAME", "unknown")
POD = env("POD_NAME", socket.gethostname())
NODE = env("NODE_NAME", "unknown")
PORT = env_int("PORT", 8080)
MODE = env("MODE", "server")
DEPENDENCIES = env_list("DEPENDENCIES")
REQUIRED_ENV = env_list("REQUIRED_ENV")

STARTUP_DELAY = env_int("STARTUP_DELAY_SECONDS", 0)
FAIL_AFTER = env_int("FAIL_AFTER_SECONDS", 0)
LEAK_MB_PER_SEC = env_int("MEMORY_LEAK_MB_PER_SEC", 0)
READY_REQUIRES_DEPS = env("READY_REQUIRES_DEPS", "true").lower() == "true"

STARTED_AT = time.time()
_leaked = []


def log(message):
    print("[%s/%s] %s" % (SERVICE, POD, message), flush=True)


def uptime():
    return time.time() - STARTED_AT


def check_dependency(target, timeout=2.0):
    """TCP connect check.  Returns (ok, detail)."""
    if ":" not in target:
        return False, "malformed dependency %r, expected host:port" % target
    host, _, port = target.rpartition(":")
    try:
        port = int(port)
    except ValueError:
        return False, "malformed port in %r" % target
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True, "connected"
    except socket.gaierror as exc:
        return False, "dns lookup failed: %s" % exc
    except OSError as exc:
        return False, "connect failed: %s" % exc


def check_all_dependencies():
    results = {}
    for target in DEPENDENCIES:
        ok, detail = check_dependency(target)
        results[target] = {"ok": ok, "detail": detail}
    return results


def start_memory_leak():
    if LEAK_MB_PER_SEC <= 0:
        return
    log("memory leak enabled: %d MiB/s" % LEAK_MB_PER_SEC)

    def leak():
        while True:
            _leaked.append(bytearray(LEAK_MB_PER_SEC * 1024 * 1024))
            time.sleep(1)

    threading.Thread(target=leak, daemon=True).start()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # quieter access log
        if self.path not in ("/healthz", "/ready", "/startupz"):
            log("%s %s" % (self.command, self.path))

    def _reply(self, status, payload):
        body = json.dumps(payload, indent=2).encode() + b"\n"
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0].rstrip("/") or "/"

        if path == "/healthz":
            if FAIL_AFTER and uptime() > FAIL_AFTER:
                self._reply(500, {"status": "unhealthy",
                                  "reason": "FAIL_AFTER_SECONDS=%d exceeded" % FAIL_AFTER})
            else:
                self._reply(200, {"status": "ok"})
            return

        if path == "/startupz":
            if uptime() < STARTUP_DELAY:
                self._reply(503, {"status": "starting",
                                  "remaining": round(STARTUP_DELAY - uptime(), 1)})
            else:
                self._reply(200, {"status": "started"})
            return

        if path == "/ready":
            deps = check_all_dependencies()
            broken = [name for name, r in deps.items() if not r["ok"]]
            if READY_REQUIRES_DEPS and broken:
                self._reply(503, {"status": "not-ready", "dependencies": deps})
            else:
                self._reply(200, {"status": "ready", "dependencies": deps})
            return

        if path in ("/", "/info"):
            self._reply(200, {
                "service": SERVICE,
                "pod": POD,
                "node": NODE,
                "uptime_seconds": round(uptime(), 1),
                "dependencies": check_all_dependencies(),
            })
            return

        # Anything else is a genuine 404.  A catch-all 200 would make every
        # probe pass no matter what path it was pointed at, which would hide a
        # whole class of misconfiguration.
        self._reply(404, {"error": "not found", "path": path,
                          "available": ["/", "/info", "/healthz", "/ready", "/startupz"]})


def run_server():
    log("listening on :%d (deps: %s)" % (PORT, ", ".join(DEPENDENCIES) or "none"))
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


def run_worker():
    log("worker loop started (deps: %s)" % (", ".join(DEPENDENCIES) or "none"))
    processed = 0
    while True:
        deps = check_all_dependencies()
        broken = [name for name, r in deps.items() if not r["ok"]]
        if broken:
            log("ERROR cannot process batch, unreachable: %s" % ", ".join(broken))
            for name in broken:
                log("  %s -> %s" % (name, deps[name]["detail"]))
        else:
            processed += 1
            log("batch %d processed" % processed)
        time.sleep(10)


def run_oneshot():
    deps = check_all_dependencies()
    for name, result in deps.items():
        log("%s -> %s (%s)" % (name, "OK" if result["ok"] else "FAIL", result["detail"]))
    broken = [name for name, r in deps.items() if not r["ok"]]
    if broken:
        log("FAILED: %d unreachable dependency(ies)" % len(broken))
        sys.exit(1)
    log("job finished successfully")


def main():
    missing = [name for name in REQUIRED_ENV if not os.environ.get(name)]
    if missing:
        log("FATAL missing required environment variables: %s" % ", ".join(missing))
        log("check the ConfigMap / Secret referenced by this pod")
        sys.exit(1)

    start_memory_leak()

    if MODE == "worker":
        run_worker()
    elif MODE == "oneshot":
        run_oneshot()
    elif MODE == "server":
        run_server()
    else:
        log("FATAL unknown MODE=%r (expected server|worker|oneshot)" % MODE)
        sys.exit(1)


if __name__ == "__main__":
    main()
