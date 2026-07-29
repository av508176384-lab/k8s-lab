#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS set env deployment/orders-api FAIL_AFTER_SECONDS=25 >/dev/null
settle 90
ticket <<'EOF'
orders-api has been flapping since the last deploy. Pods come up, serve traffic
for about half a minute, then die and come back. Restart count is climbing
steadily. /orders/ is intermittently 502.
EOF
