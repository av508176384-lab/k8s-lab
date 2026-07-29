# k8s-lab — a Kubernetes troubleshooting trainer

A practice cluster for production-troubleshooting interviews
(see the [master plan](Nb_Kubernetes_Troubleshooting_Master_Plan.md)).

The rule the whole repo is built on: **a fully working cluster first, controlled
breakage second.** Phase 1 is the healthy baseline; Phase 2 is the 30 labs in
`labs/`.

## Architecture

```
                    Ingress (nginx, host: shop.local)
                            |
                     frontend-proxy      nginx, 2 replicas
                            |
                      api-gateway        nginx, 3 replicas, HPA + PDB
                       /        \
                users-api      orders-api    python, 2 replicas each
                    |              |
                PostgreSQL       Redis    StatefulSet + PVC / Deployment
                    |
                 worker          python, init container waits for the DB

CronJob reconcile-orders — every 5 minutes, checks postgres + redis
```

Plus: 4 ConfigMaps, 2 Secrets, a 1Gi PVC, NetworkPolicies (default-deny ingress
with per-tier allow rules), a HorizontalPodAutoscaler and 2 PodDisruptionBudgets.

## Getting started

```bash
# Docker Desktop must be running
./cluster/setup.sh     # minikube: 3 nodes, CNI=calico, ingress + metrics-server
./scripts/up.sh        # deploy the shop namespace
./scripts/verify.sh    # confirm the baseline is green
```

`setup.sh` environment variables: `PROFILE` (default `k8s-lab`), `NODES=3`,
`CPUS=2`, `MEMORY=2500mb`, `K8S_VERSION=v1.31.0`, `CNI=calico`.

### Reaching the cluster from the host

On macOS with the docker driver the minikube node IP is **not routable from the
host**, so `curl http://$(minikube ip)/` will not work. Use a port-forward:

```bash
kubectl -n ingress-nginx port-forward svc/ingress-nginx-controller 8080:80
# in another terminal:
curl -H 'Host: shop.local' http://localhost:8080/users/
curl -H 'Host: shop.local' http://localhost:8080/orders/
```

`minikube -p k8s-lab tunnel` also works but wants sudo and holds the terminal.
`verify.sh` probes everything from inside the cluster, so it does not depend on
either.

### Tearing down

```bash
./scripts/down.sh              # just the shop namespace
./scripts/down.sh --cluster    # and the minikube profile
```

## Running labs

```bash
./scripts/lab.sh list          # all 30 scenarios
./scripts/lab.sh start 07      # inject one fault, print the ticket
./scripts/lab.sh random        # pick one without telling you which
./scripts/verify.sh            # your "is it fixed yet" oracle
./scripts/lab.sh solution 07   # the write-up, after you have tried
./scripts/lab.sh reset         # back to a green baseline
```

`lab.sh start` prints a ticket the way an on-call engineer would receive it —
a symptom, never a cause. Work the loop from the master plan: observe, localise,
find root cause, fix, verify.

Labs are grouped by the master plan's levels: 01-05 scheduling, 06-10
services and config, 11-15 probes and networking, 16-20 storage, images and
resources, 21-30 rollouts, ingress, nodes and multi-fault incidents.

## Design notes

**Calico instead of the default CNI.** minikube's default networking does not
enforce NetworkPolicy — policies apply but traffic still flows, which would make
every network lab a fake. Calico enforces for real; verified with a pod that is
blocked from `postgres:5432` and a `role=debug` pod that is not.

**3 nodes.** Needed for `nodeSelector`, taints/tolerations, affinity,
drain-with-PDB and Node NotReady. The last node is labelled
`workload=data,disktype=ssd` and hosts PostgreSQL; the rest are
`workload=apps,disktype=hdd`.

**One `app.py` for every Python service.** `apps/service/app.py` is mounted from
the `app-code` ConfigMap and changes behaviour purely through environment
variables. That is what lets a lab trigger a specific failure with
`kubectl set env` — no image rebuild, no registry:

| Variable | Effect |
|---|---|
| `MODE` | `server` / `worker` / `oneshot` |
| `DEPENDENCIES` | `host:port` list, checked with a TCP connect |
| `REQUIRED_ENV` | if the variable is absent → `exit 1` → CrashLoopBackOff |
| `STARTUP_DELAY_SECONDS` | `/startupz` returns 503 → startup-probe lab |
| `FAIL_AFTER_SECONDS` | `/healthz` starts returning 500 → liveness lab |
| `MEMORY_LEAK_MB_PER_SEC` | leaks memory → OOMKilled |
| `READY_REQUIRES_DEPS` | whether `/ready` depends on dependency reachability |

Endpoints: `/` (info plus dependency status), `/healthz`, `/ready`, `/startupz`.

**nginx resolves upstreams through a variable.** In `apps/proxy/*.conf` the
backend address lives in `set $upstream ...`, so DNS is resolved per request.
Otherwise nginx caches the IP at startup and a broken backend turns the proxy
into a CrashLoop instead of an honest 502 — which would hide the real cause.

**A separate `allow-kubelet-probes` policy.** Under Calico, probe traffic comes
from the node IP and is filtered like anything else. Without this rule
`default-deny-ingress` would fail every readiness and liveness probe. `up.sh`
generates the policy from the actual node IPs.

**`role=debug` in NetworkPolicy.** A pod with that label can reach everything in
the namespace, so debugging does not fight the policies:

```bash
kubectl -n shop run debug --rm -it --labels role=debug \
  --image=curlimages/curl:8.10.1 -- sh
```

## Layout

```
cluster/setup.sh          create the minikube cluster
scripts/up.sh             deploy the baseline
scripts/verify.sh         health check of the whole chain; exit code = failures
scripts/lab.sh            list / start / solution / reset for the labs
scripts/reset.sh          restore a green baseline from any broken state
scripts/down.sh           tear down
apps/service/app.py       the universal microservice
apps/proxy/*.conf         nginx configs (templated on __CLUSTER_DNS__)
k8s/base/*.yaml           baseline manifests
labs/NN-name/break.sh     fault injection
labs/NN-name/solution.md  write-up: symptom, investigation, root cause, fix
```

## Known caveats

- `kubectl` v1.25 against a v1.31 server is outside the supported ±1 skew.
  Everything here works, but upgrade (`brew upgrade kubectl`) before you trust
  odd behaviour in a lab — otherwise you will debug the client, not the cluster.
- `lab.sh reset` rebuilds the namespace from scratch (~90s) rather than trying
  to undo patches. Reliability beats speed when the whole point is to trust the
  baseline.
