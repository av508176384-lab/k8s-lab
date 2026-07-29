#!/usr/bin/env bash
# Return the cluster to a known-green baseline from ANY broken state.
#
# This deliberately rebuilds the namespace instead of trying to undo whatever a
# lab patched: `kubectl apply` leaves live-only fields alone (a lab-added
# nodeSelector would survive), so an incremental reset would silently carry
# faults into the next lab. Cluster-scoped damage (taints, cordons, node
# labels, stopped nodes, the default StorageClass) is repaired explicitly
# because deleting a namespace does not touch it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${PROFILE:-k8s-lab}"
NS=shop

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

info "Restarting any stopped nodes"
for node in $(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}'); do
  status="$(kubectl get node "$node" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"
  if [[ "$status" != "True" ]]; then
    info "  node/$node is NotReady, starting it"
    minikube -p "$PROFILE" node start "$node" || true
  fi
done

info "Uncordoning nodes and clearing lab taints"
for node in $(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}'); do
  kubectl uncordon "$node" >/dev/null 2>&1 || true
  keys="$(kubectl get node "$node" -o jsonpath='{range .spec.taints[*]}{.key}{"\n"}{end}' 2>/dev/null || true)"
  for key in $keys; do
    # The control-plane taint is legitimate cluster state, everything else on a
    # lab node was put there by a lab.
    [[ "$key" == "node-role.kubernetes.io/control-plane" ]] && continue
    kubectl taint node "$node" "${key}-" >/dev/null 2>&1 || true
  done
done

info "Restoring node labels"
NODE_LIST="$(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')"
DATA_NODE="$(echo "$NODE_LIST" | tail -1)"
for node in $NODE_LIST; do
  if [[ "$node" == "$DATA_NODE" ]]; then
    kubectl label node "$node" workload=data disktype=ssd --overwrite >/dev/null
  else
    kubectl label node "$node" workload=apps disktype=hdd --overwrite >/dev/null
  fi
done

info "Restoring the default StorageClass"
kubectl patch storageclass standard -p \
  '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}' \
  >/dev/null 2>&1 || true
# A lab may have created a decoy StorageClass; drop anything not shipped by minikube.
for sc in $(kubectl get storageclass -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}'); do
  case "$sc" in
    standard|standard-*) ;;
    *) info "  removing lab StorageClass $sc"; kubectl delete storageclass "$sc" >/dev/null 2>&1 || true ;;
  esac
done

info "Rebuilding namespace $NS"
kubectl delete namespace "$NS" --ignore-not-found --wait=true
# Released hostpath PVs from the previous run are useless and only add noise.
kubectl delete pv --field-selector status.phase=Released >/dev/null 2>&1 || true

"$ROOT/scripts/up.sh"

info "Baseline restored. Run ./scripts/verify.sh to confirm."
