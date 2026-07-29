# Lab 26: Node NotReady

## Symptom
Pods on one node stuck `Terminating` / `Unknown`; replacements appear elsewhere
after a delay. No deploy happened.

## Investigation
Widen the scope — when many unrelated pods break at once, the pod is not the
unit of failure:
```bash
kubectl get nodes
```
```
k8s-lab-m02   NotReady   <none>   40m   v1.31.0
```

```bash
kubectl describe node k8s-lab-m02 | sed -n '/Conditions/,/Addresses/p'
```
```
Ready   Unknown   NodeStatusUnknown   Kubelet stopped posting node status.
```

```bash
kubectl get pods -A -o wide --field-selector spec.nodeName=k8s-lab-m02
kubectl get events -A --sort-by=.lastTimestamp | tail -20
```

## Root cause
The kubelet on `k8s-lab-m02` stopped reporting (here: the node was powered off).
After `node-monitor-grace-period` (~40s) the node is marked `Ready=Unknown` and
tainted `node.kubernetes.io/unreachable:NoExecute`. Pods are then evicted after
their `tolerationSeconds` (default 300s), which is why recovery is slow and
staggered rather than instant.

Pods show `Terminating` forever because the API server cannot confirm deletion
with an unreachable kubelet.

## Fix
```bash
minikube -p k8s-lab node start k8s-lab-m02
kubectl get nodes -w
```

If the node is genuinely gone, delete it so the controllers stop waiting:
```bash
kubectl delete node k8s-lab-m02
```

## What the interviewer is listening for
- When many unrelated pods fail at once, you check `get nodes` before
  `describe pod`. Level of altitude matters as much as the commands.
- You can name the real diagnostic path on a live node: is the kubelet running,
  is the container runtime up, is the disk full, is there network partition
  between node and API server. `journalctl -u kubelet` on the node.
- You know the timing: ~40s to NotReady, then 300s of toleration before
  eviction. That explains "some recovered, some did not" without guessing.
- You know `Terminating` forever means the kubelet cannot confirm deletion, and
  that force-deleting pods on an unreachable node is dangerous for StatefulSets
  — it can produce two pods with the same identity and the same volume.
