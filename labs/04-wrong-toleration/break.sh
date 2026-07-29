#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

DATA_NODE="$(kubectl get nodes -l disktype=ssd -o jsonpath='{.items[0].metadata.name}')"
kubectl taint node "$DATA_NODE" dedicated=database:NoSchedule --overwrite >/dev/null
kubectl -n $NS delete pod postgres-0 --wait=false >/dev/null
settle 12
ticket <<'EOF'
We rebooted a node during maintenance. Now the database will not come back:
the postgres pod has been Pending since the reboot and every service that
talks to it is degraded. Storage team says the volume is fine.
EOF
