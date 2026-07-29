#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS set env deployment/users-api MEMORY_LEAK_MB_PER_SEC=40 >/dev/null
settle 60
ticket <<'EOF'
users-api is in a crash loop since this morning's release. It restarts within
seconds of starting. The application logs end abruptly with no stack trace,
no exception, nothing — the last line is always mid-normal-operation.
EOF
