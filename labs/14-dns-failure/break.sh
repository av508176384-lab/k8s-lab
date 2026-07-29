#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch configmap app-config --type=json -p \
  '[{"op":"replace","path":"/data/DB_HOST","value":"postgres.shop.svc.cluster.lokal"}]' >/dev/null
kubectl -n $NS rollout restart deployment/users-api >/dev/null
settle 45
ticket <<'EOF'
/users/ has been down since a config change was applied. The database itself
is healthy — psql from a debug pod connects fine and other services that use
it are unaffected. users-api pods are Running but never become Ready.
EOF
