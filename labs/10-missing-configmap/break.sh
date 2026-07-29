#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch configmap app-config --type=json -p \
  '[{"op":"remove","path":"/data/DB_HOST"},
    {"op":"add","path":"/data/DATABASE_HOST","value":"postgres.shop.svc.cluster.local"}]' >/dev/null
kubectl -n $NS rollout restart deployment/users-api >/dev/null
settle 15
ticket <<'EOF'
We renamed a few config keys for consistency and rolled the app.
users-api pods now refuse to start after the restart. The old pods were fine
until they were replaced. No application logs are available.
EOF
