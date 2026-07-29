#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment users-api --type=json -p \
  '[{"op":"replace","path":"/spec/template/spec/containers/0/ports/0/containerPort","value":8081}]' >/dev/null
settle 25
ticket <<'EOF'
A PR "standardise service ports" was merged. Since then the users-api rollout
hangs: the new pod starts, the process is clearly alive in the logs, but the
pod never becomes Ready and the deploy times out.
EOF
