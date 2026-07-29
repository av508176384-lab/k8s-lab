# Lab 05: Pending — node affinity for a topology that does not exist

## Symptom
`worker` has 0 available replicas; no batch log lines. The new pod is Pending.

## Investigation
```bash
kubectl -n shop get deploy worker
kubectl -n shop describe pod -l app=worker | sed -n '/Events/,$p'
```

```
0/3 nodes are available: 3 node(s) didn't match Pod's node affinity/selector.
```

Same message as a bad `nodeSelector` (Lab 03), so check which mechanism is in play:
```bash
kubectl -n shop get pod -l app=worker -o jsonpath='{.items[0].spec.affinity}' | jq .
kubectl get nodes -L topology.kubernetes.io/zone     # column is empty
```

## Root cause
`requiredDuringSchedulingIgnoredDuringExecution` node affinity demands
`topology.kubernetes.io/zone=eu-north1-a`. This is a single-machine minikube
cluster — no node carries a zone label at all, so the requirement can never be
satisfied.

## Fix
```bash
kubectl -n shop patch deployment worker --type=json \
  -p '[{"op":"remove","path":"/spec/template/spec/affinity"}]'
```

## What the interviewer is listening for
- You know `nodeSelector` and `nodeAffinity` produce the *same* scheduler
  message, so you check `.spec.affinity` and `.spec.nodeSelector` both.
- You can explain `required...` vs `preferred...`: with `preferred` the pod
  would have scheduled anyway, and this would have been a non-incident.
- You read the "IgnoredDuringExecution" half correctly — already-running pods
  are not evicted when labels change; only new placements are affected.
