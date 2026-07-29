# Lab 17: No default StorageClass

## Symptom
A PVC with no `storageClassName` stays Pending forever; the worker pod cannot
schedule. The same manifest works in other clusters.

## Investigation
```bash
kubectl -n shop get pvc worker-reports -o yaml | grep -i storageclass
# storageClassName is absent/empty
kubectl -n shop describe pvc worker-reports | sed -n '/Events/,$p'
```
```
no persistent volumes available for this claim and no storage class is set
```

Compare with Lab 16: there the class was named and missing; here **no class was
assigned at all**, which means the default is gone:
```bash
kubectl get storageclass
# standard   k8s.io/minikube-hostpath   ...      <- no "(default)" marker
kubectl get storageclass standard -o jsonpath='{.metadata.annotations}'
# "storageclass.kubernetes.io/is-default-class":"false"
```

## Root cause
When a PVC omits `storageClassName`, the DefaultStorageClass admission plugin
fills it in from whichever class carries
`storageclass.kubernetes.io/is-default-class: "true"`. That annotation was
flipped to `false`, so the claim is created with an empty class and waits for a
manually provisioned PV that never arrives.

Note the asymmetry: existing PVCs already have their class stamped in and keep
working. Only *new* claims break — which is why "nothing changed" felt true.

## Fix
```bash
kubectl patch storageclass standard -p \
  '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
kubectl -n shop delete pvc worker-reports   # recreate so it picks up the class
kubectl -n shop apply -f - <<'YAML'
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: worker-reports, namespace: shop }
spec:
  accessModes: ["ReadWriteOnce"]
  resources: { requests: { storage: 2Gi } }
YAML
```

## What the interviewer is listening for
- You check `kubectl get sc` for the `(default)` marker as a reflex.
- You explain that the default is applied **at PVC creation time**, so flipping
  it is a time bomb that only affects new claims — the same delayed-detonation
  pattern as Lab 10.
- You know two classes marked default is also a misconfiguration (the plugin
  then refuses to pick).
