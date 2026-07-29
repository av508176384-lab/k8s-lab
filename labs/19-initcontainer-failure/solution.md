# Lab 19: Init container never completes

## Symptom
```
NAME                      READY   STATUS     RESTARTS
worker-6d9f8c...          0/1     Init:0/1   0
```
`Init:0/1` — zero of one init containers finished. The main container has not
started, which is why `kubectl logs` needs `-c`.

## Investigation
```bash
kubectl -n shop describe pod <pod>          # look at the Init Containers block
kubectl -n shop logs <pod> -c wait-for-postgres
```
```
waiting for postgres-primary.shop.svc.cluster.local:5432 ...
waiting for postgres-primary.shop.svc.cluster.local:5432 ...
```

The init container is doing exactly what it was told — waiting for a host that
does not exist:
```bash
kubectl -n shop get svc                     # there is a "postgres", no "postgres-primary"
kubectl -n shop get deploy worker -o jsonpath='{.spec.template.spec.initContainers[0].env}' | jq .
```

## Root cause
The init container's `DB_HOST` was pointed at `postgres-primary`, a Service that
does not exist. `pg_isready` never succeeds, the `until` loop never exits, and
the pod blocks forever in `Init:0/1`.

Note this is a **hang**, not a crash: an init container that exited non-zero
would show `Init:Error` and restart per the pod's restartPolicy. Both block the
pod; they look different in `get pods`.

## Fix
`kubectl apply -f k8s/base/50-worker.yaml` does **not** work here, and the error
is worth seeing once:
```
spec.template.spec.initContainers[0].env[0].valueFrom: Invalid value: "":
may not be specified when `value` is not empty
```
Strategic-merge apply merges the two env entries by name, producing an object
with *both* `value` (live) and `valueFrom` (desired) — which the API rejects.
You have to replace the whole element:
```bash
kubectl -n shop patch deployment worker --type=json \
  -p '[{"op":"replace","path":"/spec/template/spec/initContainers/0/env/0",
        "value":{"name":"DB_HOST","valueFrom":{"configMapKeyRef":{"name":"app-config","key":"DB_HOST"}}}}]'
```

## What the interviewer is listening for
- You read `Init:0/1` correctly and reach for `logs -c <init-container>`
  immediately — the most common stumble here is not knowing you can log an init
  container at all.
- You distinguish hang (`Init:0/1` forever) from failure (`Init:Error`,
  `Init:CrashLoopBackOff`).
- You know init containers run sequentially to completion before any app
  container starts, and that this is exactly why a bad one is a full stop.
- Design comment worth making: an unbounded wait loop with no timeout turns a
  dependency outage into a silent hang. A bounded retry that exits non-zero
  surfaces the problem to the pod status.
