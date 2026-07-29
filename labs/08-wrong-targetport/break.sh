#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch svc orders-api --type=json -p \
  '[{"op":"replace","path":"/spec/ports/0/targetPort","value":9090}]' >/dev/null
settle 6
ticket <<'EOF'
/orders/ started returning 502 about an hour ago. /users/ is unaffected.
Every orders-api pod is Running and Ready, and the Service has endpoints,
so monitoring shows the service as healthy.
EOF
