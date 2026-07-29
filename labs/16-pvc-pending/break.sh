#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS apply -f - >/dev/null <<'YAML'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: worker-scratch
  namespace: shop
spec:
  accessModes: ["ReadWriteOnce"]
  storageClassName: fast-ssd
  resources:
    requests:
      storage: 5Gi
YAML

kubectl -n $NS patch deployment worker -p '{"spec":{"template":{"spec":{
  "volumes":[{"name":"scratch","persistentVolumeClaim":{"claimName":"worker-scratch"}}],
  "containers":[{"name":"worker","volumeMounts":[{"name":"scratch","mountPath":"/scratch"}]}]}}}}' >/dev/null
settle 15
ticket <<'EOF'
We added a scratch disk to the worker for temp files. The deploy went out and
the worker has not processed a single batch since. The pod is not crashing,
there are no logs, and it has been in the same state for 15 minutes.
EOF
