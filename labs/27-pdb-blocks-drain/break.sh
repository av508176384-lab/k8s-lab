#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

NODE="$(kubectl get nodes -l workload=apps,'!node-role.kubernetes.io/control-plane' \
        -o jsonpath='{.items[0].metadata.name}')"
# Tighten the budget rather than scaling the deployment down: the HPA pins
# api-gateway at minReplicas=3 and would immediately undo a scale-down.
kubectl -n $NS patch pdb api-gateway -p '{"spec":{"minAvailable":3}}' >/dev/null
kubectl cordon "$NODE" >/dev/null
settle 15
ticket <<'EOF'
Node maintenance has been stuck for over an hour. The drain command never
returns — it keeps printing "cannot evict pod as it would violate the
disruption budget" and retrying. The cluster looks healthy otherwise.
We need this node drained tonight.
EOF
