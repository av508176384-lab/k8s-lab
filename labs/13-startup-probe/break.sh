#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS set env deployment/users-api STARTUP_DELAY_SECONDS=300 >/dev/null
settle 90
ticket <<'EOF'
We added a cache warm-up step to users-api startup. Now the pod never finishes
starting — it gets killed and restarted over and over, always at about the same
point. The warm-up itself logs no errors.
EOF
