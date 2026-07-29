#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch deployment users-api --type=json -p \
  '[{"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/cpu","value":"6"}]' >/dev/null
settle 10
ticket <<'EOF'
The users-api release went out 15 minutes ago and CI is still red on
"kubectl rollout status". The service itself is answering requests, so
customers have not noticed, but the new build is not live.
Nothing unusual in the application logs.
EOF
