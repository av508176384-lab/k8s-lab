#!/usr/bin/env bash
# Remove the workload (keeps the cluster).  Pass --cluster to delete the
# minikube profile as well.
set -euo pipefail

PROFILE="${PROFILE:-k8s-lab}"

kubectl delete namespace shop --ignore-not-found --wait=true

if [[ "${1:-}" == "--cluster" ]]; then
  minikube -p "$PROFILE" delete
fi
