#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch svc users-api -p '{"spec":{"selector":{"app":"user-api"}}}' >/dev/null
settle 6
ticket <<'EOF'
GET /users/ returns 502 Bad Gateway for every request. /orders/ is fine.
All users-api pods are Running and healthy, the app logs show no incoming
requests at all, and restarting the pods changed nothing.
EOF
