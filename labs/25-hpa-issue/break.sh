#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment api-gateway --type=json -p \
  '[{"op":"remove","path":"/spec/template/spec/containers/0/resources/requests"}]' >/dev/null
settle 45
ticket <<'EOF'
Autoscaling on api-gateway stopped working. We had a traffic spike last night
and it never scaled up — stayed at the minimum the whole time. The HPA object
still exists and metrics-server is healthy ("kubectl top pods" works fine).
EOF
