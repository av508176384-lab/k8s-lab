#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"
PROFILE="${PROFILE:-k8s-lab}"

# Pick an apps node so the database is not the thing that disappears.
NODE="$(kubectl get nodes -l workload=apps,'!node-role.kubernetes.io/control-plane' \
        -o jsonpath='{.items[0].metadata.name}')"
minikube -p "$PROFILE" node stop "$NODE" >/dev/null 2>&1 || true
settle 30
ticket <<'EOF'
Capacity dropped and several pods went unavailable around 03:00. Some workloads
recovered on their own, others are still not back. Nobody deployed anything.
Monitoring shows a chunk of pods stuck in Terminating or Unknown.
EOF
