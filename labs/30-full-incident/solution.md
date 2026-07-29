# Lab 30: Full incident chain — three independent faults

## Symptom
Total outage, 503 from outside. Multiple unrelated changes landed. There is no
single root cause, and fixing any one fault leaves the site down — which is
what makes premature "found it!" conclusions expensive here.

## Approach
Work top-down and re-observe after every fix. Resist fixing the first thing you
find and declaring victory.

### 1. Edge
```bash
kubectl -n shop describe ingress shop
```
```
frontend-proxy:8080 (<error: endpoints "frontend-proxy" not found on port 8080>)
```
The Service exposes port 80; the Ingress asks for 8080.
```bash
kubectl -n shop get svc frontend-proxy       # PORT(S) 80/TCP
kubectl apply -f k8s/base/70-ingress.yaml
```

Re-check. The 503 becomes a 502 — progress, and a different fault.

### 2. Backends
```bash
kubectl -n shop get pods
kubectl -n shop get endpoints users-api orders-api
```
Both empty, but for different reasons. Handle them separately.

**users-api** — Running, never Ready:
```bash
kubectl -n shop describe pod -l app=users-api | grep -A3 Readiness
# Readiness probe failed: HTTP probe failed with statuscode: 404
kubectl -n shop patch deployment users-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"users-api","readinessProbe":{"httpGet":{"path":"/ready","port":"http"}}}]}}}}'
```

**orders-api** — Running, never Ready, but for a downstream reason:
```bash
kubectl -n shop exec deploy/orders-api -- \
  python3 -c "import urllib.request;print(urllib.request.urlopen('http://localhost:8080/ready').read())"
# redis...:6379 connect failed
kubectl -n shop get deploy redis            # 0/0  <- scaled to zero
kubectl -n shop scale deployment redis --replicas=1
```

### 3. Verify the whole path, not the piece you just touched
```bash
./scripts/verify.sh
```

## Root causes
1. Ingress backend port 8080 instead of 80 → controller has no upstream → 503.
2. `users-api` readiness probe path `/health` instead of `/ready` → 404 → no endpoints.
3. `redis` scaled to 0 → `orders-api` readiness fails → no endpoints.

## What the interviewer is listening for
This lab is scored on method, not on speed:

- **You state a hypothesis before each command** and say what result would
  confirm or kill it. Narrate: "I observe X, I think Y, I'll check with Z."
- **You re-observe after every fix.** The 503→502 transition is the signal that
  fault 1 is fixed and fault 2 is now on top. Candidates who fix all three from
  a single initial reading and never re-check get lucky, not right.
- **You resist single-root-cause bias.** After the first fix does not restore
  service, you widen the search instead of doubling down on the same theory.
- **You handle two identical symptoms with different causes.** Both APIs show
  "Running but not Ready" and they are unrelated — one is its own probe, one is
  a dependency.
- **You verify end to end at the end**, from the same vantage point the reporter
  used (outside, through the ingress), not just at the layer you last touched.
- **You keep a running note** of what you changed. In a real SEV that becomes
  the timeline, and here it stops you re-testing a fix you already made.
