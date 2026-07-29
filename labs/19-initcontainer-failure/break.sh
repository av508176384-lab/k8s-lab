#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment worker --type=json -p \
  '[{"op":"replace","path":"/spec/template/spec/initContainers/0/env/0",
     "value":{"name":"DB_HOST","value":"postgres-primary.shop.svc.cluster.local"}}]' >/dev/null
settle 25
ticket <<'EOF'
Worker stopped processing after a config change. The pod shows a status I have
not seen before — it is not Running, not Pending, not CrashLoopBackOff.
"kubectl logs" says the pod has more than one container and refuses to pick.
EOF
