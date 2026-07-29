#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS set env deployment/users-api DB_PORT=5433 >/dev/null
settle 40
ticket <<'EOF'
Deploy of users-api has been "in progress" for 20 minutes. Customers are not
affected — the site works. But the pipeline is blocked and we cannot ship
anything else behind it. The new pod is Running and its logs look normal.
EOF
