# Lab 16: Pod Pending on an unbound PVC

## Symptom
`worker` has no available replicas. The new pod is Pending with no logs.

## Investigation
```bash
kubectl -n shop describe pod -l app=worker | sed -n '/Events/,$p'
```
```
0/3 nodes are available: pod has unbound immediate PersistentVolumeClaims.
```

That message tells you to stop looking at the pod and look at storage:
```bash
kubectl -n shop get pvc
# worker-scratch   Pending
kubectl -n shop describe pvc worker-scratch | sed -n '/Events/,$p'
```
```
storageclass.storage.k8s.io "fast-ssd" not found
```

```bash
kubectl get storageclass
# standard (default)  k8s.io/minikube-hostpath
```

## Root cause
The PVC asks for `storageClassName: fast-ssd`, which does not exist in this
cluster. Nothing provisions the volume, the PVC stays Pending, and a pod with an
unbound PVC is unschedulable.

## Fix
A PVC's `storageClassName` is immutable — you must recreate the claim:
```bash
kubectl -n shop delete pvc worker-scratch
kubectl -n shop apply -f - <<'YAML'
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: worker-scratch, namespace: shop }
spec:
  accessModes: ["ReadWriteOnce"]
  storageClassName: standard
  resources: { requests: { storage: 5Gi } }
YAML
```

## What the interviewer is listening for
- You follow the chain pod → PVC → StorageClass instead of stopping at "Pending".
- `describe pvc` Events, not just `get pvc`, is where the provisioner reports.
- You know most PVC fields (`storageClassName`, and shrinking `resources`) are
  immutable, so the fix is delete-and-recreate — and you say what that costs
  when the volume holds real data.
- Bonus: you distinguish `volumeBindingMode: Immediate` from
  `WaitForFirstConsumer`, which changes whether the PVC binds before scheduling.
