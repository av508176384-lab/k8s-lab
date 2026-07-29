#!/usr/bin/env bash
# Create the minikube cluster the lab expects: 3 nodes, a CNI that actually
# enforces NetworkPolicy, an ingress controller and metrics-server.
set -euo pipefail

PROFILE="${PROFILE:-k8s-lab}"
NODES="${NODES:-3}"
CPUS="${CPUS:-2}"
MEMORY="${MEMORY:-2500mb}"
K8S_VERSION="${K8S_VERSION:-v1.31.0}"
CNI="${CNI:-calico}"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!! \033[0m %s\n' "$*"; }

command -v minikube >/dev/null || { echo "minikube is not installed"; exit 1; }
command -v kubectl  >/dev/null || { echo "kubectl is not installed"; exit 1; }

if ! docker info >/dev/null 2>&1; then
  echo "Docker daemon is not reachable. Start Docker Desktop and re-run." >&2
  exit 1
fi

if minikube -p "$PROFILE" status >/dev/null 2>&1; then
  info "Profile '$PROFILE' already exists, reusing it."
else
  info "Starting minikube profile '$PROFILE' ($NODES nodes, $CPUS cpu / $MEMORY each, CNI=$CNI)"
  minikube start \
    --profile="$PROFILE" \
    --nodes="$NODES" \
    --cpus="$CPUS" \
    --memory="$MEMORY" \
    --cni="$CNI" \
    --kubernetes-version="$K8S_VERSION" \
    --driver=docker
fi

minikube profile "$PROFILE" >/dev/null
kubectl config use-context "$PROFILE" >/dev/null

info "Enabling addons (ingress, metrics-server)"
minikube -p "$PROFILE" addons enable ingress
minikube -p "$PROFILE" addons enable metrics-server

info "Waiting for Calico to settle"
kubectl -n kube-system rollout status daemonset/calico-node --timeout=300s || \
  warn "calico-node is not fully ready yet; NetworkPolicy enforcement may lag"

info "Labelling nodes"
# Kept bash-3.2 compatible: macOS still ships /bin/bash 3.2, no mapfile there.
NODE_LIST="$(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')"
DATA_NODE="$(echo "$NODE_LIST" | tail -1)"
for node in $NODE_LIST; do
  if [[ "$node" == "$DATA_NODE" ]]; then
    kubectl label node "$node" workload=data disktype=ssd --overwrite >/dev/null
  else
    kubectl label node "$node" workload=apps disktype=hdd --overwrite >/dev/null
  fi
done
kubectl get nodes --show-labels | sed 's/,beta\.kubernetes\.io[^,]*//g'

info "Waiting for the ingress controller"
kubectl -n ingress-nginx wait --for=condition=Ready pod \
  -l app.kubernetes.io/component=controller --timeout=300s || \
  warn "ingress controller is not ready yet"

CLIENT_MINOR="$(kubectl version --client -o json 2>/dev/null | grep -o '"minor":"[0-9]*"' | head -1 | grep -o '[0-9]*' || true)"
SERVER_MINOR="$(echo "$K8S_VERSION" | cut -d. -f2)"
if [[ -n "$CLIENT_MINOR" && $((SERVER_MINOR - CLIENT_MINOR)) -gt 1 ]]; then
  warn "kubectl client is v1.$CLIENT_MINOR but the cluster is v1.$SERVER_MINOR."
  warn "Upgrade it (brew upgrade kubectl) or use: alias kubectl='minikube -p $PROFILE kubectl --'"
fi

cat <<EOF

Cluster '$PROFILE' is ready.
  node IP : $(minikube -p "$PROFILE" ip)
  next    : ./scripts/up.sh
EOF
