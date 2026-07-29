#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS delete networkpolicy allow-gateway-to-apis >/dev/null
settle 8
ticket <<'EOF'
Both /users/ and /orders/ return 502 after a security review was applied
to the namespace last night. Every pod is Running and Ready, every Service
has endpoints, and the pods answer correctly when curled by IP from a
debug pod. The gateway logs show upstream timeouts.
EOF
