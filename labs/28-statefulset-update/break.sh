#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch statefulset postgres -p \
  '{"spec":{"updateStrategy":{"type":"OnDelete","rollingUpdate":null}}}' >/dev/null
kubectl -n $NS set image statefulset/postgres postgres=postgres:16.4-alpine >/dev/null
settle 15
ticket <<'EOF'
We shipped a PostgreSQL patch upgrade two days ago. The manifest is merged,
"kubectl apply" reported the StatefulSet as configured, and CI is green.
But the running database is still on the old version and the security team
keeps flagging it. No errors anywhere.
EOF
