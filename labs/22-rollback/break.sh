#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

# Build a believable history: a harmless change, then the one that breaks.
kubectl -n $NS set env deployment/orders-api LOG_LEVEL=debug >/dev/null
kubectl -n $NS rollout status deployment/orders-api --timeout=120s >/dev/null
kubectl -n $NS set env deployment/orders-api REQUIRED_ENV=REDIS_HOST,API_KEY,SESSION_SECRET >/dev/null
settle 40
ticket <<'EOF'
Three changes went out to orders-api in the last hour. The last deploy broke it:
new pods will not start at all. We need orders-api back on the last known good
version now — root-cause analysis can wait until after the incident.
EOF
