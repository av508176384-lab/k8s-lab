#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

# Three independent faults across three layers. Fixing any one alone leaves the
# site broken, which is the entire point of the exercise.
kubectl -n $NS patch ingress shop --type=json -p \
  '[{"op":"replace","path":"/spec/rules/0/http/paths/0/backend/service/port/number","value":8080},
    {"op":"replace","path":"/spec/rules/1/http/paths/0/backend/service/port/number","value":8080}]' >/dev/null

kubectl -n $NS patch deployment users-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"users-api","readinessProbe":{"httpGet":{"path":"/health","port":"http"}}}]}}}}' >/dev/null

kubectl -n $NS scale deployment redis --replicas=0 >/dev/null

settle 45
ticket <<'EOF'
SEV-1. The shop is completely down. External monitoring reports 503 on every
endpoint. This followed a batch of infrastructure changes that several teams
merged over the weekend; the change log is incomplete and nobody is sure what
landed. Restore service.
EOF
