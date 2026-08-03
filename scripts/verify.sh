#!/usr/bin/env bash
# Is the baseline healthy?  This is the oracle for "did I actually fix it".
# Exit code = number of failing checks.
set -uo pipefail

NS=shop
FAILED=0

pass()    { printf '\033[1;32m PASS\033[0m %s\n' "$*"; }
fail()    { printf '\033[1;31m FAIL\033[0m %s\n' "$*"; FAILED=$((FAILED + 1)); }
section() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }

section "Nodes"
while read -r name ready sched; do
  [[ -z "$name" ]] && continue
  if [[ "$ready" != "True" ]]; then
    fail "node/$name is not Ready"
  elif [[ "$sched" == "true" ]]; then
    fail "node/$name is cordoned (unschedulable)"
  else
    pass "node/$name Ready and schedulable"
  fi
done < <(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.conditions[?(@.type=="Ready")].status}{" "}{.spec.unschedulable}{"\n"}{end}' 2>/dev/null)

section "CNI plugin credentials"
# Calico's install-cni is an initContainer: it writes /etc/cni/net.d/calico-
# kubeconfig once and exits, so the bound calico-cni-plugin token (24h TTL) is
# never rewritten if the refresh stalls -- e.g. when the Mac sleeps and the VM
# clock jumps past the renewal window.  Once it lapses, every CNI ADD/DEL on
# that node fails Unauthorized: new pods cannot get a sandbox and, worse,
# existing ones can never be torn down, so deletes hang forever.  calico-node
# keeps reporting 1/1 Running the whole time, which is why this needs its own
# check rather than riding on pod status.
cni_token_ttl() { # $1 = node name; prints seconds until expiry (may be negative)
  docker exec "$1" cat /etc/cni/net.d/calico-kubeconfig 2>/dev/null \
    | sed -n 's/.*token: //p' | head -1 \
    | python3 -c '
import base64, json, sys, time
tok = sys.stdin.read().strip()
if not tok:
    sys.exit(1)
payload = tok.split(".")[1]
payload += "=" * (-len(payload) % 4)
print(int(json.loads(base64.urlsafe_b64decode(payload))["exp"] - time.time()))
' 2>/dev/null
}

if ! command -v docker >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  printf '      (skipped: needs docker and python3 on the host)\n'
else
  while read -r node; do
    [[ -z "$node" ]] && continue
    ttl="$(cni_token_ttl "$node")"
    if [[ ! "$ttl" =~ ^-?[0-9]+$ ]]; then
      fail "node/$node: cannot read the Calico CNI token"
    elif [[ "$ttl" -le 0 ]]; then
      fail "node/$node: Calico CNI token EXPIRED $(( -ttl / 3600 ))h ago — pod teardown will hang (kubectl -n kube-system rollout restart daemonset/calico-node)"
    elif [[ "$ttl" -lt 3600 ]]; then
      fail "node/$node: Calico CNI token expires in $(( ttl / 60 ))m — refresh it before it lapses"
    else
      pass "node/$node: Calico CNI token valid for $(( ttl / 3600 ))h"
    fi
  done < <(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null)
fi

section "Workload readiness"
# A rollout that is stuck leaves the OLD pods ready, so readyReplicas alone
# would report green while the new revision never lands.  updatedReplicas is
# what catches that.
check_ready() {
  local kind=$1 name=$2 desired ready updated
  desired="$(kubectl -n "$NS" get "$kind" "$name" -o jsonpath='{.spec.replicas}' 2>/dev/null)"
  ready="$(kubectl   -n "$NS" get "$kind" "$name" -o jsonpath='{.status.readyReplicas}'   2>/dev/null)"
  updated="$(kubectl -n "$NS" get "$kind" "$name" -o jsonpath='{.status.updatedReplicas}' 2>/dev/null)"
  ready="${ready:-0}"; updated="${updated:-0}"
  if [[ -z "$desired" ]]; then
    fail "$kind/$name is missing"
  elif [[ "$ready" != "$desired" ]]; then
    fail "$kind/$name $ready/$desired ready"
  elif [[ "$updated" != "$desired" ]]; then
    fail "$kind/$name rollout stuck: only $updated/$desired pods run the current revision"
  else
    pass "$kind/$name $ready/$desired ready"
  fi
}
check_ready statefulset postgres
check_ready deployment redis
for d in users-api orders-api api-gateway frontend-proxy worker; do
  check_ready deployment "$d"
done

section "Pod states"
BAD="$(kubectl -n "$NS" get pods --no-headers 2>/dev/null | awk '
  $3 != "Running" && $3 != "Completed" { print "      " $1 "  " $3 "  restarts=" $4 }')"
if [[ -z "$BAD" ]]; then
  pass "no pods in a failing state"
else
  fail "pods not in a healthy state:"
  echo "$BAD"
fi

section "Service endpoints"
for svc in postgres redis users-api orders-api api-gateway frontend-proxy; do
  n="$(kubectl -n "$NS" get endpoints "$svc" \
        -o jsonpath='{range .subsets[*]}{.addresses[*].ip}{end}' 2>/dev/null | wc -w | tr -d ' ')"
  if [[ "${n:-0}" -gt 0 ]]; then pass "svc/$svc -> $n endpoint(s)"; else fail "svc/$svc has no endpoints"; fi
done

section "Storage"
phase="$(kubectl -n "$NS" get pvc data-postgres-0 -o jsonpath='{.status.phase}' 2>/dev/null)"
[[ "$phase" == "Bound" ]] && pass "pvc/data-postgres-0 Bound" || fail "pvc/data-postgres-0 is ${phase:-missing}"
UNBOUND="$(kubectl -n "$NS" get pvc --no-headers 2>/dev/null | awk '$2 != "Bound" { print "      " $1 "  " $2 }')"
[[ -n "$UNBOUND" ]] && { fail "unbound PVCs:"; echo "$UNBOUND"; }

section "Autoscaling and disruption budgets"
# metrics-server needs ~80s after a rollout before the HPA can compute a ratio.
# Without this retry a verify run straight after a reset reports a fault that
# does not exist — and an oracle that cries wolf is worse than a slow one.
cond=""
for _ in 1 2 3 4 5 6 7 8; do
  cond="$(kubectl -n "$NS" get hpa api-gateway -o jsonpath='{.status.conditions[?(@.type=="ScalingActive")].status}' 2>/dev/null)"
  [[ "$cond" == "True" ]] && break
  sleep 15
done
[[ "$cond" == "True" ]] && pass "hpa/api-gateway is reading metrics" \
                        || fail "hpa/api-gateway ScalingActive=${cond:-unknown} (no metrics?)"

# A PDB at zero allowed disruptions blocks every drain and node upgrade, which
# looks fine in `get pods` and only shows up when maintenance hangs.
while read -r name allowed; do
  [[ -z "$name" ]] && continue
  if [[ "${allowed:-0}" -ge 1 ]]; then
    pass "pdb/$name allows $allowed disruption(s)"
  else
    fail "pdb/$name allows 0 disruptions — drains will hang"
  fi
done < <(kubectl -n "$NS" get pdb -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.disruptionsAllowed}{"\n"}{end}' 2>/dev/null)

section "Request paths"
# Everything is probed from inside the cluster: with minikube's docker driver
# on macOS the node IP is not routable from the host, so a host-side curl would
# report a broken cluster that is in fact fine.
kubectl -n "$NS" delete pod lab-probe --ignore-not-found --wait=true >/dev/null 2>&1
E2E="$(kubectl -n "$NS" run lab-probe --rm -i --restart=Never \
        --labels role=debug --image=curlimages/curl:8.10.1 --quiet -- \
        sh -c '
          echo "== users"
          curl -sf -m 8 http://frontend-proxy/users/ || echo "USERS-FAILED"
          echo "== orders"
          curl -sf -m 8 http://frontend-proxy/orders/ || echo "ORDERS-FAILED"
          echo "== ingress"
          curl -s -o /dev/null -w "ingress-status=%{http_code}\n" -m 8 \
            -H "Host: shop.local" \
            http://ingress-nginx-controller.ingress-nginx.svc.cluster.local/
        ' 2>&1)"

grep -q '"service": "users-api"' <<< "$E2E" \
  && pass "frontend-proxy -> api-gateway -> users-api" \
  || fail "path to users-api is broken"
grep -q '"service": "orders-api"' <<< "$E2E" \
  && pass "frontend-proxy -> api-gateway -> orders-api" \
  || fail "path to orders-api is broken"
grep -q 'ingress-status=200' <<< "$E2E" \
  && pass "ingress (Host: shop.local) -> 200" \
  || fail "ingress returned $(grep -o 'ingress-status=[0-9]*' <<< "$E2E" | head -1)"

if grep -qE 'FAILED|ingress-status=(000|[45]|3)' <<< "$E2E"; then
  sed 's/^/      /' <<< "$E2E"
fi

section "Recent warnings"
kubectl -n "$NS" get events --field-selector type=Warning \
  --sort-by=.lastTimestamp 2>/dev/null | tail -8

if [[ "$FAILED" -eq 0 ]]; then
  printf '\n\033[1;32mBaseline is GREEN.\033[0m\n'
else
  printf '\n\033[1;31mBaseline has %d failing check(s).\033[0m\n' "$FAILED"
fi
exit "$FAILED"
