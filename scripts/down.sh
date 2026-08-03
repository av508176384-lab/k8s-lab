#!/usr/bin/env bash
# Remove the workload (keeps the cluster).  Pass --cluster to delete the
# minikube profile as well.
set -euo pipefail

PROFILE="${PROFILE:-k8s-lab}"
NS=shop
TIMEOUT="${TIMEOUT:-120s}"

# With --cluster the whole profile goes away, which takes the namespace with
# it.  Deleting the namespace first buys nothing and only exposes the teardown
# to a stuck finalizer, so skip straight to the profile delete.
if [[ "${1:-}" == "--cluster" ]]; then
  minikube -p "$PROFILE" delete
  exit 0
fi

if ! kubectl delete namespace "$NS" --ignore-not-found --wait=true --timeout="$TIMEOUT"; then
  cat >&2 <<EOF

namespace/$NS did not finish terminating within $TIMEOUT.

The usual cause is an expired Calico CNI token on one of the nodes: kubelet
can no longer tear down pod sandboxes ('plugin type="calico" failed (delete)
... connection is unauthorized: Unauthorized') so every pod sits in
Terminating forever, and the namespace waits on the pods.  calico-node still
reports 1/1 Running throughout, so nothing else flags it.

Diagnose:

  ./scripts/verify.sh    # see the "CNI plugin credentials" section
  kubectl -n $NS get pods
  kubectl get ns $NS -o jsonpath='{.status.conditions}' | tr ',' '\n'

Fix, then re-run this script:

  kubectl -n kube-system rollout restart daemonset/calico-node
EOF
  exit 1
fi
