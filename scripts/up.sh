#!/usr/bin/env bash
# Deploy (or re-deploy) the healthy baseline into the `shop` namespace.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NS=shop
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

kubectl cluster-info >/dev/null 2>&1 || {
  echo "No reachable cluster. Run ./cluster/setup.sh first." >&2; exit 1; }

info "Namespace"
kubectl apply -f "$ROOT/k8s/base/00-namespace.yaml"

# nginx needs a literal resolver IP; take it from the running cluster.
CLUSTER_DNS="$(kubectl -n kube-system get svc kube-dns -o jsonpath='{.spec.clusterIP}')"
info "Cluster DNS resolver: $CLUSTER_DNS"
sed "s/__CLUSTER_DNS__/$CLUSTER_DNS/" "$ROOT/apps/proxy/frontend.conf" > "$TMP/default.conf"
kubectl -n "$NS" create configmap nginx-frontend --from-file="$TMP/default.conf" \
  --dry-run=client -o yaml | kubectl apply -f -
sed "s/__CLUSTER_DNS__/$CLUSTER_DNS/" "$ROOT/apps/proxy/gateway.conf" > "$TMP/default.conf"
kubectl -n "$NS" create configmap nginx-gateway --from-file="$TMP/default.conf" \
  --dry-run=client -o yaml | kubectl apply -f -

info "Application code ConfigMap"
kubectl -n "$NS" create configmap app-code --from-file="$ROOT/apps/service/app.py" \
  --dry-run=client -o yaml | kubectl apply -f -

info "Ensuring node labels (postgres pins to disktype=ssd)"
if ! kubectl get nodes -l disktype=ssd -o name | grep -q node; then
  LAST_NODE="$(kubectl get nodes -o jsonpath='{.items[-1:].metadata.name}')"
  kubectl label node "$LAST_NODE" workload=data disktype=ssd --overwrite >/dev/null
fi

info "Baseline manifests"
kubectl apply -f "$ROOT/k8s/base/"

# Kubelet probes originate from the node IP, and Calico filters that traffic
# too -- without this the default-deny policy would fail every probe.
info "Allowing kubelet probes from node IPs"
NODE_IPS="$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.addresses[?(@.type=="InternalIP")].address}{"\n"}{end}')"
{
  cat <<'HEAD'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-kubelet-probes
  namespace: shop
spec:
  podSelector: {}
  policyTypes: ["Ingress"]
  ingress:
    - from:
HEAD
  while read -r ip; do
    [[ -n "$ip" ]] && echo "        - ipBlock: { cidr: $ip/32 }"
  done <<< "$NODE_IPS"
} > "$TMP/probes.yaml"
kubectl apply -f "$TMP/probes.yaml"

info "Waiting for workloads"
kubectl -n "$NS" rollout status statefulset/postgres --timeout=300s
kubectl -n "$NS" rollout status deployment/redis --timeout=180s
for d in users-api orders-api api-gateway frontend-proxy worker; do
  kubectl -n "$NS" rollout status "deployment/$d" --timeout=300s
done

info "Done. Run ./scripts/verify.sh to confirm the baseline is green."
