#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment worker -p '{"spec":{"template":{"spec":{"affinity":{"nodeAffinity":
  {"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":
  [{"key":"topology.kubernetes.io/zone","operator":"In","values":["eu-north1-a"]}]}]}}}}}}}' >/dev/null
settle 10
ticket <<'EOF'
Background job processing stopped. The queue is growing and no batches have
been logged since the last deploy. Nobody touched the worker code — the only
change in the PR was "pin workers to the primary availability zone".
EOF
