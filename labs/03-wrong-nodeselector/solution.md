# Lab 03: Pending — nodeSelector matches no node

## Symptom
New `users-api` pod is Pending. `kubectl logs` is empty — because the container
was never created, so there is nothing to log. That is a signal in itself:
**no logs + Pending means the scheduler, not the app.**

## Investigation
```bash
kubectl -n shop describe pod <pending-pod> | sed -n '/Events/,$p'
```

```
0/3 nodes are available: 3 node(s) didn't match Pod's node affinity/selector.
```

```bash
kubectl -n shop get pod <pending-pod> -o jsonpath='{.spec.nodeSelector}'
kubectl get nodes -l disktype=nvme          # empty
kubectl get nodes -L disktype,workload      # what labels actually exist
```

## Root cause
The pod template asks for `disktype=nvme`. The cluster only has `disktype=ssd`
(the data node) and `disktype=hdd`. No node matches, so the pod is unschedulable.

## Fix
Either drop the selector or point it at a label that exists:
```bash
kubectl -n shop patch deployment users-api --type=json \
  -p '[{"op":"remove","path":"/spec/template/spec/nodeSelector"}]'
```

## What the interviewer is listening for
- "Pending with no logs" immediately points at scheduling.
- You verify the label exists with `kubectl get nodes -l ...` rather than
  trusting the manifest.
- You know `-L` prints label columns — a fast way to compare intent vs reality.
- You mention the alternative fix (label a node) and why it is usually wrong
  here: it makes the cluster match a typo instead of fixing the typo.
