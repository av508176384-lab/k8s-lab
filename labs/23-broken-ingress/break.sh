#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch ingress shop --type=json -p \
  '[{"op":"replace","path":"/spec/rules/0/http/paths/0/backend/service/name","value":"frontend-proxy-v2"},
    {"op":"replace","path":"/spec/rules/1/http/paths/0/backend/service/name","value":"frontend-proxy-v2"}]' >/dev/null
settle 8
ticket <<'EOF'
The site is down from the internet — every request returns 503 Service
Temporarily Unavailable. But from inside the cluster everything works:
all pods Ready, all services have endpoints, and curling frontend-proxy
from a debug pod returns a correct response.
EOF
