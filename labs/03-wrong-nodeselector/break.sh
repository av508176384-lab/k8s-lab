#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment users-api -p \
  '{"spec":{"template":{"spec":{"nodeSelector":{"disktype":"nvme"}}}}}' >/dev/null
settle 10
ticket <<'EOF'
Platform team migrated our node pools last night. This morning the users-api
deployment refuses to roll out — the new pod never starts and there is nothing
in its logs at all ("kubectl logs" returns empty).
EOF
