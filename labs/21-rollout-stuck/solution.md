# Lab 21: Rollout stuck behind a readiness gate

## Symptom
`rollout status` hangs. Site works. New pod Running, logs look clean.

## Investigation
```bash
kubectl -n shop rollout status deployment/users-api --timeout=10s
kubectl -n shop get deploy users-api
# READY 2/2  UP-TO-DATE 1  AVAILABLE 2   <- UP-TO-DATE < DESIRED is the tell
kubectl -n shop get rs -l app=users-api
```

Two ReplicaSets are alive: the old one with 2 Ready pods (serving traffic) and
the new one with a pod that never becomes Ready. `maxUnavailable: 0` is what
protects the users and also what makes the rollout wait forever.

```bash
kubectl -n shop get pods -l app=users-api    # the new pod is 0/1 READY
kubectl -n shop exec <new-pod> -- \
  python3 -c "import urllib.request;print(urllib.request.urlopen('http://localhost:8080/ready').read())"
```
```
"postgres.shop.svc.cluster.local:5433": {"ok": false, "detail": "connect failed: Connection refused"}
```

Port 5433, not 5432:
```bash
kubectl -n shop get deploy users-api -o jsonpath='{..env}' | jq '.[]|select(.name|test("DB_PORT|DEPENDENCIES"))'
```

## Root cause
`DB_PORT` was overridden to `5433`. `DEPENDENCIES` is built as
`$(DB_HOST):$(DB_PORT)`, so the readiness check now probes a port PostgreSQL
does not listen on. Readiness never passes → the new ReplicaSet never scales up
→ the rollout never completes.

## Fix
```bash
kubectl -n shop set env deployment/users-api DB_PORT-       # back to the ConfigMap value
kubectl -n shop rollout status deployment/users-api
```

## What the interviewer is listening for
- You read `UP-TO-DATE` / `AVAILABLE` in `get deploy`, not just `READY`.
- You can explain why there was no outage: `maxUnavailable: 0` keeps the old
  ReplicaSet serving until the new pods are Ready. This is a *safe* failure —
  say so, it shows you understand the strategy rather than just the symptom.
- You mention `progressDeadlineSeconds` (default 600s), after which the
  Deployment reports `ProgressDeadlineExceeded` — visible in
  `kubectl describe deploy` conditions.
- Connection **refused** (not timeout, not NXDOMAIN) tells you the host is right
  and the port is wrong. Same three-way split as Lab 14.
