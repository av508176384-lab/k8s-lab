#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment orders-api --type=json -p \
  '[{"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"24Gi"}]' >/dev/null
settle 10
ticket <<'EOF'
Someone "tuned the JVM heap settings" on orders-api this morning.
Since then the deployment shows 2/2 ready but the change never took effect,
and a third orders-api pod has been sitting there for 20 minutes doing nothing.
EOF
