# Lab 01: Pending — insufficient CPU

## Symptom
`users-api` rollout never completes. Traffic is fine because the old ReplicaSet
is still serving; `maxUnavailable: 0` means the old pods are not removed until
the new ones are Ready.

## Investigation
```bash
kubectl -n shop rollout status deployment/users-api --timeout=10s
kubectl -n shop get pods -l app=users-api          # one pod Pending
kubectl -n shop describe pod <pending-pod>          # read Events first
```

Events say:
```
0/3 nodes are available: 3 Insufficient cpu.
```

Confirm the ask against what the nodes have:
```bash
kubectl -n shop get pod <pending-pod> -o jsonpath='{.spec.containers[0].resources}'
kubectl describe node <node> | grep -A6 "Allocated resources"
```

## Root cause
The new revision requests `cpu: 6`. Every node has 2 allocatable CPUs, so the
scheduler cannot place the pod anywhere. Note this is about **requests**, not
usage — the scheduler never looks at actual consumption.

## Fix
```bash
kubectl -n shop set resources deployment/users-api \
  --requests=cpu=50m --limits=cpu=300m
kubectl -n shop rollout status deployment/users-api
```

## What the interviewer is listening for
- You read `describe pod` Events **before** opening any YAML.
- You can say why the app kept working: rolling update with `maxUnavailable: 0`.
- You distinguish requests (scheduling) from limits (runtime throttling/kill).
- You check node allocatable rather than guessing.
