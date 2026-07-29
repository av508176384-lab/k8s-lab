#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

# Strategic merge uses `name` as the merge key for env, so this rewrites exactly
# one variable regardless of its position in the list.
kubectl -n $NS patch deployment orders-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"orders-api","env":[{"name":"API_KEY","valueFrom":{"secretKeyRef":
  {"name":"api-keys","key":"API_KEY_V2"}}}]}]}}}}' >/dev/null
settle 15
ticket <<'EOF'
Security rotated our API credentials this morning and asked us to redeploy.
After the redeploy the orders-api pod will not start. It is not crashing —
it never reaches the point of running, and "kubectl logs" returns an error.
EOF
