# Lab 12: Liveness probe restarting a container in a loop

## Symptom
`orders-api` pods cycle: Running → restart → Running. `RESTARTS` climbs.
`/orders/` flaps between 200 and 502.

## Investigation
```bash
kubectl -n shop get pods -l app=orders-api    # RESTARTS increasing
kubectl -n shop describe pod <pod>
```

Two things to read in `describe`:
```
Last State:  Terminated
  Reason:    Error
  Exit Code: 137
Events:
  Liveness probe failed: HTTP probe failed with statuscode: 500
  Container orders-api failed liveness probe, will be restarted
```

Exit code 137 = SIGKILL (128+9) — the kubelet killed it, the app did not exit
on its own. Confirm from the previous container's logs:
```bash
kubectl -n shop logs <pod> --previous
```

## Root cause
`FAIL_AFTER_SECONDS=25` was set on the deployment, so `/healthz` starts
returning 500 after 25 seconds of uptime. The liveness probe sees three
consecutive failures and restarts the container, forever.

## Fix
```bash
kubectl -n shop set env deployment/orders-api FAIL_AFTER_SECONDS-
kubectl -n shop rollout status deployment/orders-api
```

## What the interviewer is listening for
- `--previous` is your reflex for a restarting container; the current log only
  shows the healthy first seconds.
- You decode exit codes: 137 = SIGKILL (liveness or OOM), 143 = SIGTERM
  (graceful shutdown), 1 = the app exited on its own.
- You can name the real-world version of this bug: a liveness probe whose
  timeout is shorter than the app's worst-case latency, so load causes restarts,
  which causes more load. Liveness should test "is the process wedged", not
  "are dependencies healthy" — that is readiness's job.
