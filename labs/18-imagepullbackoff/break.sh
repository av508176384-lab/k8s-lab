#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS set image deployment/users-api users-api=python:3.11-alpin3 >/dev/null
settle 30
ticket <<'EOF'
Release pipeline reports the users-api deploy as failed. The old version is
still serving traffic so there is no customer impact yet, but we cannot ship.
The new pod has been stuck for several minutes.
EOF
