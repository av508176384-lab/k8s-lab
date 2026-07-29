# Lab 07: containerPort does not match what the process listens on

## Symptom
New `users-api` pod is Running but never Ready. Logs show the app started
normally (`listening on :8080`). The rollout is stuck.

## Investigation
```bash
kubectl -n shop get pods -l app=users-api      # 0/1 READY on the new pod
kubectl -n shop describe pod <new-pod> | sed -n '/Events/,$p'
```

```
Readiness probe failed: Get "http://10.244.x.y:8081/ready": connection refused
```

`connection refused` — something is listening on the pod, just not there:
```bash
kubectl -n shop logs <new-pod> | head -3       # "listening on :8080"
kubectl -n shop get pod <new-pod> -o jsonpath='{.spec.containers[0].ports}'
```

## Root cause
`containerPort` was changed to 8081 while the application still binds 8080.
Both the probes and `svc/users-api` reference the port **by name** (`http`), so
one edit silently repointed the probes and the Service at a dead port.

## Fix
```bash
kubectl -n shop patch deployment users-api --type=json \
  -p '[{"op":"replace","path":"/spec/template/spec/containers/0/ports/0/containerPort","value":8080}]'
```

## What the interviewer is listening for
- You separate **connection refused** (nothing listening on that port) from
  **timeout** (packets dropped — think NetworkPolicy or wrong IP).
- You know `containerPort` is documentation for the scheduler/Service, not a
  binding instruction: changing it does not move the listener.
- You spot the blast radius of named ports — one value feeding probes *and* the
  Service targetPort.
