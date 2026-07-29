#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

# Order matters: strip the default BEFORE creating the claim, otherwise the
# admission plugin stamps the class onto it and the fault never appears.
kubectl patch storageclass standard -p \
  '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}' >/dev/null

kubectl -n $NS apply -f - >/dev/null <<'YAML'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: worker-reports
  namespace: shop
spec:
  accessModes: ["ReadWriteOnce"]
  resources:
    requests:
      storage: 2Gi
YAML

kubectl -n $NS patch deployment worker -p '{"spec":{"template":{"spec":{
  "volumes":[{"name":"reports","persistentVolumeClaim":{"claimName":"worker-reports"}}],
  "containers":[{"name":"worker","volumeMounts":[{"name":"reports","mountPath":"/reports"}]}]}}}}' >/dev/null
settle 15
ticket <<'EOF'
Adding a reports volume to the worker. The manifest is identical to how every
other team declares a volume — no storage class, we rely on the cluster default.
The claim never binds and the pod will not schedule. Cluster admins say
"nothing changed on our side".
EOF
