#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment users-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"users-api","readinessProbe":{"httpGet":{"path":"/readyz","port":"http"}}}]}}}}' >/dev/null
settle 30
ticket <<'EOF'
/users/ is returning 502. The users-api pods are Running, the process is up,
and if I curl the pod IP directly from another pod I get a valid response.
But the deployment shows 0/2 ready and it never recovers.
EOF
