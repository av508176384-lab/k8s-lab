#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_lib.sh"

kubectl -n $NS patch ingress shop --type=json -p \
  '[{"op":"add","path":"/spec/tls","value":[{"hosts":["shop.local"],"secretName":"shop-tls"}]},
    {"op":"add","path":"/metadata/annotations/nginx.ingress.kubernetes.io~1force-ssl-redirect","value":"true"}]' >/dev/null
settle 10
ticket <<'EOF'
We enabled HTTPS on shop.local this morning. Now nothing works: plain HTTP
requests get redirected, and HTTPS fails in every browser and curl with a
certificate error naming some "Kubernetes Ingress Controller Fake Certificate".
EOF
