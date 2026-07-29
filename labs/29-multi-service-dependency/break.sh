#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch svc redis -p '{"spec":{"selector":{"app":"redis-primary"}}}' >/dev/null
kubectl -n $NS rollout restart deployment/orders-api >/dev/null
settle 45
ticket <<'EOF'
Checkout is failing. /orders/ returns 502 for every request while /users/ is
completely fine. orders-api pods are Running but the deployment shows 0 ready.
The orders-api team swears they did not deploy anything today.
Redis pods are Running and healthy.
EOF
