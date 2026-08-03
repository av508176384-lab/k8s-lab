# k8s-lab, explained from zero

This document assumes you know **nothing** about Kubernetes. It explains what this
repository is, why it exists, every piece of the cluster it builds, every
abbreviation you will meet, and what all of it corresponds to in a real production
system.

Read it once end to end before you start the labs. Every term is defined before it
is used.

- [1. Why this repo exists](#1-why-this-repo-exists)
- [2. The vocabulary, from zero](#2-the-vocabulary-from-zero)
- [3. This cluster's architecture](#3-this-clusters-architecture)
- [4. Deployment, step by step](#4-deployment-step-by-step)
- [5. Short names and abbreviations](#5-short-names-and-abbreviations)
- [6. What this maps to in real life](#6-what-this-maps-to-in-real-life)
- [7. A five-minute orientation walkthrough](#7-a-five-minute-orientation-walkthrough)

Companion documents: [`README.md`](../README.md) is the command reference;
[`Nb_Kubernetes_Troubleshooting_Master_Plan.md`](../Nb_Kubernetes_Troubleshooting_Master_Plan.md)
is the lab syllabus. This document is the *why*.

---

## 1. Why this repo exists

### The goal

There is a kind of technical interview where you are handed terminal access to a
Kubernetes cluster that is broken in some unspecified way, and asked to find and fix
the problem while explaining your reasoning out loud. You are not asked to write
code. You are asked to *diagnose*.

This repository is a practice range for that interview. It builds a small but
genuinely realistic cluster, then gives you 30 scripted ways to break it.

### The rule the whole repo is built on

> **A fully working cluster first, controlled breakage second.**

This ordering is the single most important design decision here, and it is worth
understanding why.

If you break a cluster that was never verified to be healthy, you cannot tell your
deliberate fault from a pre-existing one. You start chasing a symptom, find something
that looks wrong, fix it, and nothing improves — because what you found was always
like that. You have learned nothing except how to waste an hour.

So the repo is split in two phases:

- **Phase 1** builds a baseline and proves it healthy. `./scripts/verify.sh` is the
  proof. It is called the *oracle* throughout, because it is the authority on the
  question "is it fixed yet?"
- **Phase 2** is the 30 labs in [`labs/`](../labs). Each one injects exactly one
  known fault (except lab 30, which injects three).

Because the baseline is trusted, anything the oracle reports as failing is something
*you* need to fix. That is what makes the practice honest.

### The loop you are practising

From the master plan:

1. **Observe** — what is actually wrong, in terms of symptoms
2. **Localize** — which component, which layer
3. **Find root cause** — not the symptom, the cause
4. **Fix**
5. **Verify** — with the oracle, not with a feeling
6. **Continue to the next issue**

And two rules that matter more than any command:

> **Never start by reading YAML.** Start by observing the running system. The YAML is
> what someone *intended*; the cluster is what is *happening*. Read the intention
> only once you know which part of reality disagrees with it.

> **Never guess.** Narrate every step: "I observe… my hypothesis is… I will verify it
> with… the output confirms… now I will fix it…" An interviewer is grading your
> reasoning, not your typing speed.

### The real-life framing

This is a flight simulator. Nobody learns engine-out procedure during an actual
engine-out. The value is not that the cluster is realistic in scale — it obviously
is not, it runs on your laptop — but that the *failure modes* and the *diagnostic
method* are identical to production. A Service with no endpoints looks exactly the
same on three nodes as on three hundred.

---

## 2. The vocabulary, from zero

Terms are ordered so that each one only depends on earlier ones. Every definition is
anchored to a real object in *this* cluster.

Two ideas run through everything. Learn them first:

**Idea 1 — desired state versus actual state.** You never tell Kubernetes to *do*
things. You tell it what you *want*, and background processes called controllers loop
forever trying to make reality match. "I want 3 copies of api-gateway running" is a
desired state; the controller notices when only 2 are running and starts another.

Almost every fault in `labs/` is a controller that *cannot* close the gap between
desired and actual. And the reason it cannot is almost always written down, in
`kubectl describe` or in the event log. That is why `describe` comes so early in the
command order — you are reading the controller's complaint.

**Idea 2 — labels are the only glue.** Kubernetes objects do not hold references to
each other by name. They *select* each other by label, like a database query. A
Service does not know which Pods belong to it; it asks "give me every Pod labelled
`app=users-api`" and routes to whatever comes back.

This is powerful and it is also the source of a whole class of silent failure. Change
a label and nothing errors — the query simply returns nothing, and traffic quietly
goes nowhere. That is [lab 06](../labs/06-wrong-service-selector) and it is one of
the most common real-world outages there is.

### The building blocks

**Container** — one process plus every file it needs, isolated from the rest of the
machine. It is not a virtual machine; it shares the host's kernel. Think "a program
with its own private filesystem".

**Image** — a frozen, read-only template that a container is started from. This
cluster uses four: `python:3.11-alpine`, `nginx:1.27-alpine`, `postgres:16-alpine`,
`redis:7-alpine`. All four are public, official, and already-built. **This repo never
builds an image** — a deliberate choice explained in
[Layer 4](#layer-4--three-tricks-that-would-otherwise-confuse-you).

**Pod** — the smallest thing Kubernetes runs. Kubernetes never runs a container
directly; it runs a Pod, which is a wrapper around one or more containers that share
one IP address and one storage context. In this cluster nearly every Pod holds
exactly one container. The `worker` Pod is the exception — see *initContainer* below.

A Pod is **mortal and disposable**. It gets an IP, it dies, its replacement gets a
different IP. Nothing should ever be configured to point at a Pod IP. This is why
Services exist.

**Node** — a machine that runs Pods. In a real cluster this is a server or a cloud
VM. Here, each node is a **Docker container pretending to be a machine** (image
`gcr.io/k8s-minikube/kicbase:v0.0.50`). This cluster has 3 of them.

**Cluster** — all the nodes plus the software that manages them. Here it is a
*minikube profile* named `k8s-lab`. minikube is a tool that builds throwaway
Kubernetes clusters on one computer; a profile is one such cluster, and you can have
several (`minikube profile list` shows them).

**Control plane** — the brain. A set of components, normally on dedicated nodes, that
decide what should run where. Detailed in
[Layer 2](#layer-2--the-control-plane-the-brain).

**kubelet** — the agent running on *every* node. It takes instructions from the
control plane, starts and stops containers, and reports back. It is also what runs
health probes — remember this, because it explains a
[NetworkPolicy subtlety](#layer-5--the-network-security-model) later.

**`kubectl`** — the command-line client. It talks to exactly one thing: the API
server. Every `kubectl get`, `describe`, `logs` is an HTTP request to that one
endpoint.

**Namespace** — a folder for objects, used to group and isolate them. This cluster
has three that matter: `kube-system` (Kubernetes' own components), `ingress-nginx`
(the traffic entry point), and **`shop`** (the demo application — where you will spend
all your time). `kubectl` defaults to the `default` namespace, so almost every
command in the labs needs `-n shop`.

**Label** — an arbitrary `key=value` tag on an object. `app=users-api`,
`tier=backend`, `disktype=ssd`.

**Selector** — a query over labels. `app=users-api` as a selector means "every object
carrying that label". See *Idea 2* above.

### Ways to run Pods

You rarely create Pods directly. You create a controller that manages them for you.

**Deployment** — "keep N identical, interchangeable Pods running." Handles rolling
updates: change the image, and it starts new Pods and retires old ones gradually, so
the service never fully goes down. Six of this cluster's workloads are Deployments.

**ReplicaSet** — the layer beneath a Deployment that actually maintains the Pod count.
You do not create these; each Deployment creates one per revision. This matters
because it is what makes **rollback** possible ([lab 22](../labs/22-rollback)) — the
old ReplicaSet is still there, scaled to zero, remembering the previous
configuration.

**StatefulSet** — like a Deployment, but for Pods that are *not* interchangeable.
Each gets a stable name (`postgres-0`, never a random suffix) and keeps its own
storage across restarts. Used for databases. Here: `postgres`.

**DaemonSet** — "run exactly one copy on every node." Used for per-node agents. Here:
`calico-node` (networking) and `kube-proxy` (routing), 3 copies each.

**Job** — run a Pod until it completes successfully, then stop. Not a service, a task.

**CronJob** — create a Job on a schedule, like Unix cron. Here: `reconcile-orders`,
every 5 minutes (`*/5 * * * *`).

**initContainer** — a container inside a Pod that must run **to completion** before
the main container starts. This is how you express "do not start until X is ready."
The `worker` Pod uses one to wait for PostgreSQL to accept connections; see
[`k8s/base/50-worker.yaml`](../k8s/base/50-worker.yaml). If it never finishes, the
Pod sits in status `Init:0/1` forever — that is
[lab 19](../labs/19-initcontainer-failure).

### Networking

**Service** — a stable name and IP in front of a changing set of Pods. Solves the
"Pods are mortal" problem. A Service of type **ClusterIP** (all six in `shop`) gets a
virtual IP reachable only inside the cluster. Type **NodePort** additionally opens a
port on every node, reachable from outside — the ingress controller uses this.

The virtual IP is not attached to any network interface. `kube-proxy` programs
kernel rules on every node so that packets to it get rewritten to a real Pod IP.
This is why a Service can never be "down" as such — it is a routing rule, not a
process.

**Endpoints** — the actual list of Pod IPs a Service currently routes to, produced by
running its selector. **`kubectl get endpoints` is the single most valuable command
in this whole repo.** If a Service has no endpoints, its selector matches nothing, or
the Pods it matches are not *ready*. Either way, traffic goes nowhere and there is no
error message anywhere.

**DNS** — every Service gets a DNS name, served by `coredns` inside the cluster. The
full form is:

```
<service>.<namespace>.svc.cluster.local
```

So `postgres.shop.svc.cluster.local` is the `postgres` Service in the `shop`
namespace. You will see this exact pattern in every `DEPENDENCIES` and `DB_HOST`
value in this repo. From inside the same namespace, `postgres` alone also works —
this repo uses the long form deliberately, because it is unambiguous and it is what
production configuration looks like. If DNS breaks, every one of these names stops
resolving at once ([lab 14](../labs/14-dns-failure)).

**Ingress** — rules for letting HTTP traffic in from *outside* the cluster, based on
hostname and URL path. An Ingress object is only a rule; something has to enforce
it. That something is the **ingress controller** — here, nginx, running in the
`ingress-nginx` namespace. This cluster's Ingress routes host `shop.local` to the
`frontend-proxy` Service.

**CNI** (Container Network Interface) — the plugin that gives Pods IP addresses and
carries packets between nodes. This cluster uses **Calico**, and that choice is
load-bearing; see [Layer 5](#layer-5--the-network-security-model).

**NetworkPolicy** — a firewall rule for Pod-to-Pod traffic, expressed with label
selectors. Two things about it constantly surprise people:

1. It is **allow-list based**. As soon as *any* policy selects a Pod, everything not
   explicitly allowed to that Pod is denied.
2. It is enforced by the CNI, not by Kubernetes. If your CNI does not implement it,
   the objects exist, `kubectl get netpol` shows them, and **nothing is enforced**.
   Silently.

### Configuration and storage

**ConfigMap** — non-secret configuration, as key/value pairs or whole files. Can be
injected as environment variables or mounted as files. This cluster uses both, and
uses a ConfigMap for something slightly unusual — shipping application source code.

**Secret** — the same idea, intended for sensitive values. Be clear-eyed about this:
by default a Secret is only **base64-encoded, not encrypted**. It is access-controlled,
not secure by itself. Here: `db-credentials` and `api-keys`.

**PersistentVolume (PV)** — a piece of real storage in the cluster.

**PersistentVolumeClaim (PVC)** — a request for storage: "I need 1Gi, writable by one
node." Pods reference the claim, not the volume.

**StorageClass** — describes a *kind* of storage and, crucially, how to create it on
demand. When a PVC names a StorageClass, a provisioner creates a matching PV
automatically. This cluster has one, `standard`, backed by the
`storage-provisioner` Pod.

The relationship, and the failure mode:

```
     Pod  ──uses──▶  PVC  ──bound to──▶  PV
                      │
                      └── if nothing can create a matching PV,
                          the PVC stays "Pending" forever, and
                          so does every Pod that mounts it
```

That is [lab 16](../labs/16-pvc-pending) and [lab 17](../labs/17-storageclass). Note
what happens to the *symptom*: you see a Pod stuck in `Pending`. The cause is two
objects away.

### Health, resources, and resilience

**Probes** — periodic checks the kubelet runs against a container. There are three,
they do different jobs, and confusing them causes real outages:

| Probe | Question it answers | What happens on failure |
|---|---|---|
| **startupProbe** | "Has it finished booting?" | Keeps the other two probes disabled until it passes. Kills the container if it never does. |
| **readinessProbe** | "Can it serve traffic *right now*?" | Pod is removed from Service endpoints. **Not restarted.** |
| **livenessProbe** | "Is it wedged and beyond saving?" | Container is **restarted**. |

The distinction that matters: readiness failing takes you out of rotation; liveness
failing kills you. A liveness probe pointed at something that depends on a
*downstream* service will restart your healthy container because someone else's
database is slow. That is a classic self-inflicted outage, and it is
[lab 12](../labs/12-liveness-probe).

Every Python service here serves three endpoints for exactly this:
`/startupz`, `/ready`, `/healthz`.

**Requests and limits** — resources declared per container:

- **request** — the amount *guaranteed*. The scheduler uses this, and only this, to
  decide whether a Pod fits on a node. Requests are about **placement**.
- **limit** — the ceiling. Exceed the CPU limit and you get throttled (slow). Exceed
  the memory limit and the kernel **kills** the container: status `OOMKilled`
  ([lab 20](../labs/20-oomkilled)).

The consequence beginners miss: a Pod can be `Pending` on a cluster that is 95%
idle, because scheduling is decided by the *sum of requests*, not by actual usage.
That is [labs 01 and 02](../labs/01-pending-cpu).

**HorizontalPodAutoscaler (HPA)** — adjusts a Deployment's replica count based on a
metric. Here: `api-gateway`, target 70% CPU, between 3 and 6 replicas. An HPA needs
two things to work: a metrics source (`metrics-server`) *and* CPU **requests** set on
the containers, because "70% CPU" means 70% of the request. Remove the request and
the HPA has no denominator and gives up — [lab 25](../labs/25-hpa-issue).

**PodDisruptionBudget (PDB)** — "never voluntarily take me below N available Pods."
Protects against *voluntary* disruption: draining a node for maintenance, a cluster
upgrade. It does not protect against crashes. Here: `api-gateway` needs ≥2 available,
`users-api` needs ≥1.

A PDB is a safety belt that can also trap you. If it allows **0** disruptions, every
`kubectl drain` hangs forever and your cluster upgrade stalls — with nothing looking
wrong in `kubectl get pods`. That is [lab 27](../labs/27-pdb-blocks-drain), and it is
why `verify.sh` explicitly checks `disruptionsAllowed >= 1`.

### Controlling where Pods land

**nodeSelector** — "only schedule me on a node with these labels." The simplest form.
`postgres` uses `disktype: ssd`.

**Node affinity** — the same idea with expressions, `In`/`NotIn`/`Exists`, and a
"preferred" mode that is a wish rather than a requirement.

**Taint and toleration** — the inverse, and the direction of it is the confusing part.
A **taint** on a node repels Pods: "nothing runs here." A **toleration** on a Pod is
permission to ignore a specific taint. The node pushes away; the Pod must opt in.
Control-plane nodes are normally tainted so that ordinary workloads stay off them.

**topologySpreadConstraints** — "spread my replicas across nodes rather than piling
them up." `api-gateway` uses this with `whenUnsatisfiable: ScheduleAnyway`, meaning
*prefer* to spread but never refuse to schedule over it.

All five of these mechanisms produce the same symptom when they are wrong —
`Pending` — and the difference is only visible in the events from
`kubectl describe pod`. Labs 01–05 are five different causes wearing one costume.
Learning to tell them apart quickly is the entire point of Level 1.

---

## 3. This cluster's architecture

Everything below was read from the running cluster, not just from the manifests.

### Layer 1 — the machines

Three nodes, Kubernetes v1.31.0, container runtime Docker 29.2.1. Each node is a
Docker container on your Mac, on the private network `192.168.58.0/24`:

| Node | Role | IP | Labels | Runs |
|---|---|---|---|---|
| `k8s-lab` | control-plane | 192.168.58.2 | `workload=apps`, `disktype=hdd` | control plane, ingress, CoreDNS |
| `k8s-lab-m02` | worker | 192.168.58.3 | `workload=apps`, `disktype=hdd` | application Pods |
| `k8s-lab-m03` | worker | 192.168.58.4 | `workload=data`, `disktype=ssd` | **PostgreSQL**, application Pods |

**Why three nodes?** Because a whole class of failure is invisible on one node. With
a single node you cannot demonstrate `nodeSelector` mismatches, taints and
tolerations, node affinity, draining a node with a PDB in the way, or a node going
`NotReady`. That is labs 03, 04, 05, 26 and 27 — a sixth of the syllabus — plus
every "why is this Pod on the wrong machine" question an interviewer might ask.

**Why the `disktype=ssd` label is not just decoration.** `postgres` really is pinned
to `k8s-lab-m03` with `nodeSelector: {disktype: ssd}`
([`k8s/base/10-postgres.yaml`](../k8s/base/10-postgres.yaml)). The label is a live
part of the topology rather than something invented for one lab. Delete it and
PostgreSQL becomes unschedulable — which is exactly the shape of a real incident where
someone relabels a node pool during maintenance.

Note that this cluster's control-plane node is **not** tainted, so it runs ordinary
workloads too. That is a minikube convenience, not production practice.

### Layer 2 — the control plane (the brain)

These live in the `kube-system` namespace. One line each, and what breaks when it
does:

| Component | What it does | Notes |
|---|---|---|
| `etcd` | The cluster's database. The **only** stateful component — every object you ever create lives here. | Lose it, lose everything. Real clusters back it up. |
| `kube-apiserver` | The single front door. `kubectl`, controllers and kubelets all talk only to this. | If it is down, `kubectl` returns connection errors and nothing can be changed. |
| `kube-scheduler` | Decides *which node* each new Pod goes to. | This is the component labs 01–05 are arguing with. A `Pending` Pod is the scheduler saying "no node fits, and here is why." |
| `kube-controller-manager` | Runs the reconcile loops: Deployment, ReplicaSet, Job, endpoints, and dozens more. | This is *Idea 1* in executable form. |
| `kube-proxy` | DaemonSet, one per node. Programs the kernel rules that make Service virtual IPs work. | |
| `coredns` | In-cluster DNS. Resolves `*.svc.cluster.local`. | Single replica here — [lab 14](../labs/14-dns-failure). |
| `calico-node` | DaemonSet, one per node. Pod networking **and NetworkPolicy enforcement**. | See Layer 5. |
| `calico-kube-controllers` | Calico's own control loop. | |
| `metrics-server` | Collects CPU/memory from kubelets. | Powers `kubectl top` and the HPA. No metrics-server → no autoscaling. |
| `storage-provisioner` | Creates PersistentVolumes on demand for the `standard` StorageClass. | |

Plus, in the `ingress-nginx` namespace, `ingress-nginx-controller` — the cluster's
edge. It is exposed as a NodePort Service on ports **32334** (HTTP) and **32646**
(HTTPS).

### Layer 3 — the `shop` application

The request path, top to bottom:

```
                    outside world
                          │
                          ▼
            ┌─────────────────────────────┐
            │  Ingress  (host: shop.local)│   ingress-nginx namespace
            └─────────────┬───────────────┘
                          ▼
                   frontend-proxy            nginx, 2 replicas
                          │                  the only tier Ingress talks to
                          ▼
                     api-gateway             nginx, 3 replicas, HPA 3-6, PDB >= 2
                     /          \
                    ▼            ▼
              users-api        orders-api     python, 2 replicas each
                  │                │
                  ▼                ▼
             PostgreSQL          Redis        StatefulSet + 1Gi PVC / Deployment
                  ▲
                  │
               worker                         python, 1 replica
                                              initContainer waits for the DB

  CronJob reconcile-orders — every 5 min, checks postgres:5432 and redis:6379
```

The same thing as a diagram that renders on GitHub:

```mermaid
graph TD
    Client[outside world] --> ING["Ingress<br/>host: shop.local"]
    ING --> FP["frontend-proxy<br/>nginx x2"]
    FP --> GW["api-gateway<br/>nginx x3 + HPA + PDB"]
    GW --> UA["users-api<br/>python x2"]
    GW --> OA["orders-api<br/>python x2"]
    UA --> PG[("PostgreSQL<br/>StatefulSet + PVC")]
    OA --> RD[("Redis")]
    W["worker<br/>python x1"] --> PG
    CJ["CronJob reconcile-orders<br/>every 5 min"] --> PG
    CJ --> RD
```

Every workload, and what it stands in for:

| Object | Kind | Replicas | Image | Real-life counterpart |
|---|---|---|---|---|
| `frontend-proxy` | Deployment | 2 | nginx | Edge tier, a.k.a. BFF (Backend For Frontend) — TLS termination, routing |
| `api-gateway` | Deployment | 3 (HPA 3–6, PDB ≥2) | nginx | API gateway, fans out to backends |
| `users-api` | Deployment | 2 | python | Business microservice, database-backed |
| `orders-api` | Deployment | 2 | python | Business microservice, cache-backed |
| `postgres` | StatefulSet + 1Gi PVC | 1 | postgres | The primary datastore |
| `redis` | Deployment | 1 | redis | Cache / queue |
| `worker` | Deployment + initContainer | 1 | python | Async background consumer |
| `reconcile-orders` | CronJob `*/5 * * * *` | — | python | Nightly reconciliation batch |

Note that **every container listens on port 8080** internally, while every Service
exposes port **80**. Services map one to the other by *port name* (`targetPort: http`),
not by number. That indirection is deliberate: it is the thing
[lab 07](../labs/07-wrong-containerport) and [lab 08](../labs/08-wrong-targetport)
break, and getting comfortable with `port` vs `targetPort` vs `containerPort` is
worth the effort.

The supporting objects:

- **5 ConfigMaps** — `app-config` (shared DB/Redis host and port settings),
  `postgres-init` (a SQL schema, auto-run on first start), `app-code` (the Python
  source), `nginx-frontend` and `nginx-gateway` (the two nginx configs). A sixth,
  `kube-root-ca.crt`, is injected automatically into every namespace by Kubernetes;
  ignore it.
- **2 Secrets** — `db-credentials` (Postgres user/password/dbname), `api-keys`.
- **1 PVC** — `data-postgres-0`, 1Gi, `ReadWriteOnce`, StorageClass `standard`. Its
  name is generated by the StatefulSet: `<volumeClaimTemplate>-<statefulset>-<ordinal>`.
- **8 NetworkPolicies** — see Layer 5.
- **1 HPA, 2 PDBs** — on `api-gateway` and `users-api`.

### Layer 4 — three tricks that would otherwise confuse you

If you read the manifests cold, three things look strange. All three are deliberate,
and each one exists to prevent a specific problem.

#### 1. One `app.py` runs four different services

[`apps/service/app.py`](../apps/service/app.py) is a single ~220-line Python script.
It is not baked into an image; it is stored in the `app-code` ConfigMap and
**mounted into the Pod at `/app`**. The container is stock `python:3.11-alpine` with
`command: ["python3", "/app/app.py"]`.

The same script backs `users-api`, `orders-api`, `worker` and `reconcile-orders`. Its
entire behaviour comes from environment variables:

| Variable | Effect | Used by |
|---|---|---|
| `MODE` | `server` (HTTP), `worker` (loop), `oneshot` (run once and exit) | all |
| `DEPENDENCIES` | `host:port` list, checked with a TCP connect | all |
| `REQUIRED_ENV` | names that must be present; if any is missing → `exit 1` | all |
| `STARTUP_DELAY_SECONDS` | `/startupz` returns 503 for this long | [lab 13](../labs/13-startup-probe) |
| `FAIL_AFTER_SECONDS` | `/healthz` starts returning 500 after this long | [lab 12](../labs/12-liveness-probe) |
| `MEMORY_LEAK_MB_PER_SEC` | allocates memory every second until killed | [lab 20](../labs/20-oomkilled) |
| `READY_REQUIRES_DEPS` | whether `/ready` reflects dependency health | [lab 11](../labs/11-readiness-probe) |

**Why:** it means a lab can produce a precise, realistic failure with a single
`kubectl set env` or `kubectl patch`. No image build, no registry, no push, no
credentials. The alternative — a Dockerfile per failure mode — would make the repo
slow to use and impossible to run offline.

**Why this matters to you as a debugger:** when you `kubectl exec` into a Pod here,
the code you find in `/app` came from a ConfigMap. Edit the ConfigMap and every Pod
mounting it eventually sees the change. That is unusual, and worth knowing before it
surprises you.

#### 2. nginx holds its upstream in a variable

In [`apps/proxy/gateway.conf`](../apps/proxy/gateway.conf) the backend is not written
directly into `proxy_pass`. It goes through a variable:

```nginx
resolver 10.96.0.10 valid=10s ipv6=off;
...
set $upstream_users users-api.shop.svc.cluster.local;
proxy_pass http://$upstream_users:80;
```

**Why:** nginx resolves a *literal* hostname in `proxy_pass` exactly once, at startup.
If the name does not resolve at that moment, nginx **refuses to start**. Your proxy
Pod goes into `CrashLoopBackOff`, and the symptom now points at the proxy — which is
perfectly healthy — instead of at the backend that is actually broken.

With the name in a variable, nginx re-resolves per request (honouring `valid=10s`)
and a dead backend produces an honest **502 Bad Gateway**. The symptom stays where
the cause is.

This is a genuine production nginx gotcha, not a lab artefact. It is worth
remembering for its own sake.

#### 3. `$(VAR)` expansion inside environment variables

In [`k8s/base/20-users-api.yaml`](../k8s/base/20-users-api.yaml):

```yaml
- name: DB_HOST
  valueFrom:
    configMapKeyRef: { name: app-config, key: DB_HOST }
- name: DB_PORT
  valueFrom:
    configMapKeyRef: { name: app-config, key: DB_PORT }
- name: DEPENDENCIES
  value: "$(DB_HOST):$(DB_PORT)"      # <-- expands at Pod creation
```

Kubernetes expands `$(VAR)` in env values — but **only from entries declared above it
in the same list**. Order matters; move `DEPENDENCIES` to the top and you get the
literal string `$(DB_HOST):$(DB_PORT)`.

**Why it is done this way:** it makes the ConfigMap genuinely drive what the readiness
probe checks. Change `DB_HOST` in `app-config` and the dependency check follows,
rather than silently drifting out of sync with a hardcoded duplicate. That is what
makes [lab 10](../labs/10-missing-configmap) and
[lab 29](../labs/29-multi-service-dependency) behave like real cascading failures.

### Layer 5 — the network security model

**Why Calico and not minikube's default CNI.** minikube's default networking accepts
NetworkPolicy objects and does not enforce them. `kubectl get netpol` lists your
policies, `kubectl describe` shows the rules, and traffic flows anyway. Every network
lab would be a fake, and worse, you would learn a false belief: "policies applied, so
traffic is blocked."

Calico enforces for real. This was verified when the repo was built: a plain Pod
cannot reach `postgres:5432`, and a Pod labelled `role=debug` can.

The eight policies form a layered story. All of them govern **ingress only** —
outbound traffic stays open, both so DNS keeps working and so that egress
restrictions can be introduced deliberately by a lab.

**Step 1 — deny everything.** `default-deny-ingress` selects every Pod in the
namespace (`podSelector: {}`) and allows nothing. Because policies are allow-lists,
this single object makes the entire namespace unreachable.

**Step 2 — one narrow allow per hop.** Each policy opens exactly one edge of the
architecture diagram, on exactly one port:

| Policy | Allows | To reach | On |
|---|---|---|---|
| `allow-ingress-controller-to-frontend` | pods in `ingress-nginx` namespace | `frontend-proxy` | 8080 |
| `allow-frontend-to-gateway` | `app=frontend-proxy` | `api-gateway` | 8080 |
| `allow-gateway-to-apis` | `app=api-gateway` | `users-api`, `orders-api` | 8080 |
| `allow-clients-to-postgres` | `users-api`, `worker`, `reconcile-orders` | `postgres` | 5432 |
| `allow-clients-to-redis` | `orders-api`, `reconcile-orders` | `redis` | 6379 |

Read that table against the diagram in Layer 3 — they are the same graph. Note what
is *absent*: `orders-api` cannot reach PostgreSQL, and `users-api` cannot reach Redis.
That is least privilege, and it is why [lab 15](../labs/15-networkpolicy) is nasty —
removing one row from this table produces a partial outage with no error in any log,
just timeouts.

**Step 3 — let the kubelet's probes through.** `allow-kubelet-probes` is **generated at
deploy time** by [`scripts/up.sh`](../scripts/up.sh) from the real node IPs, as
`ipBlock` entries.

**Why it has to exist:** health probes come from the **kubelet on the node**, not from
another Pod. Under Calico that traffic is filtered like anything else. Without this
policy, `default-deny-ingress` drops every readiness and liveness probe, every Pod is
marked unready, every Service loses its endpoints, and the whole namespace collapses —
for a reason that appears nowhere obvious.

**Why it is generated rather than committed:** node IPs depend on the Docker network
minikube happened to create. Hardcoding `192.168.58.x` in a YAML file would work on
this machine and mysteriously fail on the next one.

**Step 4 — an escape hatch for debugging.** `allow-debug-pods` lets any Pod labelled
`role=debug` reach everything in the namespace. Without it you would spend every
network lab fighting your own firewall instead of diagnosing it:

```bash
kubectl -n shop run debug --rm -it --labels role=debug \
  --image=curlimages/curl:8.10.1 -- sh
```

`verify.sh` uses the same trick for its end-to-end probe.

---

## 4. Deployment, step by step

Three commands. Each one is expanded below into what actually happens, and — more
usefully — *why the steps are in that order*.

```bash
./cluster/setup.sh     # build the cluster
./scripts/up.sh        # deploy the application
./scripts/verify.sh    # prove it is healthy
```

### Step 1 — `./cluster/setup.sh`, build the cluster

Safe to re-run: if the profile already exists it is reused, not rebuilt.

It first checks that `minikube` and `kubectl` are installed and that the Docker daemon
is reachable — Docker Desktop must be running, since the nodes *are* Docker
containers.

Then:

```bash
minikube start \
  --profile=k8s-lab \
  --nodes=3 \
  --cpus=2 \
  --memory=2500mb \
  --cni=calico \
  --kubernetes-version=v1.31.0 \
  --driver=docker
```

All of these are overridable by environment variable: `PROFILE`, `NODES`, `CPUS`,
`MEMORY`, `K8S_VERSION`, `CNI`. Note `--cpus` and `--memory` are **per node**, so
three nodes want 6 CPUs and ~7.5 GiB from Docker Desktop.

Then, in order:

1. **Enable the `ingress` and `metrics-server` addons.** minikube installs the nginx
   ingress controller and metrics-server for you.
2. **Wait for `daemonset/calico-node` to be ready.** This wait exists because
   NetworkPolicy enforcement lags Calico's own startup. Deploying the app before
   Calico settles gives you policies that are not yet enforced — the exact false
   confidence the whole design is trying to avoid.
3. **Label the nodes.** The **last** node in the list gets
   `workload=data,disktype=ssd`; the rest get `workload=apps,disktype=hdd`. PostgreSQL
   will land on the labelled one.
4. **Wait for the ingress controller Pod.**
5. **Warn on version skew.** Kubernetes supports `kubectl` within ±1 minor version of
   the server. If yours is further out, you get a warning — because otherwise you will
   eventually spend an hour debugging your client instead of the cluster.

### Step 2 — `./scripts/up.sh`, deploy the application

The ordering is the interesting part.

1. **Create the `shop` Namespace.** Nothing else can be created until its folder
   exists.

2. **Read the live CoreDNS IP and template the nginx configs.**

   ```bash
   CLUSTER_DNS="$(kubectl -n kube-system get svc kube-dns -o jsonpath='{.spec.clusterIP}')"
   sed "s/__CLUSTER_DNS__/$CLUSTER_DNS/" apps/proxy/frontend.conf > .../default.conf
   ```

   Then create the `nginx-frontend` and `nginx-gateway` ConfigMaps from the results.

   **Why:** nginx's `resolver` directive needs a **literal IP address** — it will not
   accept a hostname. So the DNS Service IP cannot be committed to the repo; it has to
   be read from whatever cluster you are actually deploying to. Hence the
   `__CLUSTER_DNS__` placeholder.

3. **Create the `app-code` ConfigMap** from `apps/service/app.py` — the trick from
   Layer 4.

4. **Ensure node labels exist.** A guard in case the cluster was created by hand rather
   than by `setup.sh`. Without a node labelled `disktype=ssd`, PostgreSQL would be
   permanently `Pending`.

5. **Apply the manifests:** `kubectl apply -f k8s/base/`.

   The numeric filename prefixes encode intended order:

   ```
   00-namespace.yaml        the folder
   01-secrets.yaml          credentials
   02-configmaps.yaml       configuration
   10-postgres.yaml         data tier
   11-redis.yaml
   20-users-api.yaml        backend tier
   21-orders-api.yaml
   30-api-gateway.yaml      gateway tier
   40-frontend-proxy.yaml   edge tier
   50-worker.yaml           async
   60-cronjob.yaml          batch
   70-ingress.yaml          external entry
   80-hpa-pdb.yaml          scaling and disruption policy
   90-networkpolicies.yaml  firewall, last
   ```

   Be clear about what this ordering does and does not buy you. `kubectl apply` on a
   directory submits everything in one pass; the numbers are documentation of *intent*
   and a guarantee that the Namespace comes first. They do **not** make Kubernetes wait
   for the data tier before starting the backends. Ordering at runtime is the job of
   readiness probes and initContainers, which is precisely why this cluster has them.

6. **Generate and apply `allow-kubelet-probes`** from the real node IPs (Layer 5,
   step 3).

7. **Wait for the rollouts**, in dependency order: `postgres` first, then `redis`, then
   the five Deployments.

   ```bash
   kubectl -n shop rollout status statefulset/postgres --timeout=300s
   kubectl -n shop rollout status deployment/redis --timeout=180s
   for d in users-api orders-api api-gateway frontend-proxy worker; do
     kubectl -n shop rollout status "deployment/$d" --timeout=300s
   done
   ```

Expect the first run to take a couple of minutes, mostly pulling four images onto
three nodes.

> **A known rough edge.** The CronJob becomes active the moment step 5 applies it —
> before the waits in step 7 finish. If its first 5-minute tick lands in that window,
> PostgreSQL may not yet accept connections, and you get one permanently `Failed` Job
> sitting in the namespace: a red herring that belongs to no lab. If you see a
> `Failed` `reconcile-orders-*` Job aged the same as the cluster, that is what it is.
> `kubectl -n shop delete job <name>` clears it.

### Step 3 — `./scripts/verify.sh`, the oracle

The most important script in the repo. **Its exit code is the number of failing
checks**, so it works in a conditional: `./scripts/verify.sh && echo fixed`.

It checks, in order:

| Section | What it asserts |
|---|---|
| Nodes | every node `Ready` **and** not cordoned |
| Workload readiness | for each workload, ready replicas *and* updated replicas equal desired |
| Pod states | no Pod outside `Running` / `Completed` |
| Service endpoints | all six `shop` Services have ≥1 endpoint |
| Storage | `data-postgres-0` is `Bound`, and no PVC is unbound |
| Autoscaling / disruption | HPA `ScalingActive=True`; every PDB allows ≥1 disruption |
| Request paths | real HTTP requests through the full chain, and through the Ingress |
| Recent warnings | prints the last few Warning events |

Three details in it teach real lessons:

**It checks `updatedReplicas`, not just `readyReplicas`.** When a rollout is stuck,
the *old* Pods are still running and still Ready. Count only readiness and you report
a healthy cluster while the new version has never actually landed anywhere. That is
[lab 21](../labs/21-rollout-stuck), and this one line is what catches it.

**It probes from inside the cluster.** With minikube's docker driver on macOS the node
IP is **not routable from your host**, so `curl http://$(minikube ip)/` fails on a
perfectly healthy cluster. `verify.sh` therefore launches a short-lived
`curlimages/curl` Pod labelled `role=debug` and curls from in there. An oracle that
reports false failures is worse than no oracle.

To reach the app from your Mac, use a port-forward:

```bash
kubectl -n ingress-nginx port-forward svc/ingress-nginx-controller 8080:80
# then, in another terminal:
curl -H 'Host: shop.local' http://localhost:8080/users/
curl -H 'Host: shop.local' http://localhost:8080/orders/
```

**It retries the HPA check for up to two minutes.** `metrics-server` needs ~80 seconds
after a rollout before the HPA can compute a ratio. Without the retry, a `verify.sh`
run straight after a reset reports a fault that does not exist — and an oracle that
cries wolf is worse than a slow one.

### Running the labs

```bash
./scripts/lab.sh list          # all 30 scenarios, grouped by level
./scripts/lab.sh start 07      # inject one fault, print the ticket
./scripts/lab.sh random        # inject one without telling you which
./scripts/lab.sh random 3      # ... from level 3 only
./scripts/verify.sh            # your "is it fixed yet" oracle
./scripts/lab.sh solution 07   # the write-up — after you have tried
./scripts/lab.sh reset         # back to a green baseline
```

`lab.sh start` prints a ticket the way an on-call engineer receives one: **a symptom,
never a cause.** Then you work the loop.

The five levels:

| Level | Labs | Theme |
|---|---|---|
| 1 | 01–05 | Scheduling — everything that produces `Pending` |
| 2 | 06–10 | Services and configuration |
| 3 | 11–15 | Probes and networking |
| 4 | 16–20 | Storage, images, resources |
| 5 | 21–30 | Rollouts, ingress, nodes, multi-fault incidents |

`lab.sh reset` rebuilds the namespace from scratch (~90s) rather than trying to undo
patches. Slower, but you can trust the result — and trusting the baseline is the whole
premise.

---

## 5. Short names and abbreviations

### `kubectl` resource short names

Every one of these is real on this cluster (from `kubectl api-resources`). `kubectl
get po` is `kubectl get pods`.

| Short | Full | What it is |
|---|---|---|
| `po` | pods | the running unit |
| `no` | nodes | machines |
| `ns` | namespaces | folders |
| `svc` | services | stable name in front of Pods |
| `ep` | endpoints | the Pod IPs a Service resolves to |
| `deploy` | deployments | N interchangeable Pods |
| `rs` | replicasets | the layer under a Deployment |
| `sts` | statefulsets | Pods with identity and storage |
| `ds` | daemonsets | one Pod per node |
| `cj` | cronjobs | scheduled Jobs |
| `cm` | configmaps | configuration |
| `pvc` | persistentvolumeclaims | a request for storage |
| `pv` | persistentvolumes | actual storage |
| `sc` | storageclasses | a kind of storage + how to provision it |
| `ing` | ingresses | external HTTP routing rules |
| `netpol` | networkpolicies | Pod-to-Pod firewall |
| `hpa` | horizontalpodautoscalers | replica autoscaling |
| `pdb` | poddisruptionbudgets | voluntary-disruption floor |
| `sa` | serviceaccounts | a Pod's identity |
| `ev` | events | the cluster's log of what happened |
| `quota` | resourcequotas | per-namespace caps |
| `limits` | limitranges | per-namespace defaults |
| `crd`, `crds` | customresourcedefinitions | user-defined object types |
| `csr` | certificatesigningrequests | cert requests |
| `pc` | priorityclasses | scheduling priority / preemption |
| `rc` | replicationcontrollers | pre-Deployment legacy |
| `cs` | componentstatuses | deprecated health view |
| `anp`, `banp` | (baseline)adminnetworkpolicies | cluster-wide network policy (alpha) |

**The trap worth knowing:** **`secrets` and `jobs` have no short name.** There is no
`sec`, and `job` is not an abbreviation — `kubectl get job` works only because
`kubectl` accepts the singular form of any resource. So `kubectl get secret` is fine,
`kubectl get sec` is an error. Verify any of this yourself with:

```bash
kubectl api-resources | grep -E '^(secrets|jobs) '
```

You can also combine them in one query, which is how you get a fast overview:

```bash
kubectl -n shop get cm,secret,pvc,ing,netpol,hpa,pdb
```

### Jargon

| Term | Expansion | Meaning |
|---|---|---|
| **CNI** | Container Network Interface | the plugin giving Pods IPs and enforcing NetworkPolicy. Here: Calico |
| **CRI** | Container Runtime Interface | how the kubelet talks to the container runtime. Here: Docker |
| **CSI** | Container Storage Interface | how storage plugins attach volumes |
| **RBAC** | Role-Based Access Control | who may do what to which objects |
| **SA** | ServiceAccount | the identity a Pod uses against the API server |
| **VIP** | Virtual IP | a Service's ClusterIP — a routing rule, not an interface |
| **FQDN** | Fully Qualified Domain Name | e.g. `postgres.shop.svc.cluster.local` |
| **TTL** | Time To Live | how long a cached answer stays valid |
| **CP** | control plane | the cluster's brain |
| **BFF** | Backend For Frontend | an edge service shaping data for a UI — what `frontend-proxy` stands for |
| **PVC / PV / SC** | see [above](#configuration-and-storage) | claim / volume / class |
| **HPA / PDB** | see [above](#health-resources-and-resilience) | autoscaler / disruption budget |
| **STS / DS** | StatefulSet / DaemonSet | |

### Pod status strings and what they actually mean

This is the table to internalise. In an interview you will read one of these and be
expected to name the likely causes immediately.

| Status | Means | First thing to check |
|---|---|---|
| `Running` | all containers started | not the same as *ready* — check the READY column |
| `Pending` | not yet placed on a node, or PVC unbound | `kubectl describe pod` → Events. Labs 01–05, 16, 17 |
| `ContainerCreating` | placed, still pulling the image / mounting volumes | normal briefly; if stuck, a volume or image problem |
| `Init:0/1` | initContainer has not finished | `kubectl logs <pod> -c <init-name>`. Lab 19 |
| `CrashLoopBackOff` | starts, exits, restarts, with growing delay | `kubectl logs --previous`. Missing env, unreachable dependency, bad config |
| `ImagePullBackOff` | cannot pull the image | image name typo, wrong registry, missing pull secret. Lab 18 |
| `ErrImagePull` | the pull attempt that precedes the above | same causes |
| `OOMKilled` | exceeded its **memory limit**; the kernel killed it | in `describe` under Last State. Lab 20 |
| `Evicted` | the node reclaimed resources and threw the Pod off | node under memory or disk pressure |
| `Completed` | exited 0 — correct and final for a Job | not a fault |
| `Terminating` | being deleted; waiting on `terminationGracePeriodSeconds` | stuck here → a finalizer or an unresponsive process |

### Node and controller states

| String | Means |
|---|---|
| `Ready` | the kubelet is healthy and reporting |
| `NotReady` | the kubelet stopped reporting. Lab 26 |
| `SchedulingDisabled` | cordoned — existing Pods stay, new ones stay away |
| `MemoryPressure` / `DiskPressure` / `PIDPressure` | node resource conditions; trigger eviction |
| `Unschedulable` | no node satisfies this Pod's requirements |
| `BackoffLimitExceeded` | a Job exhausted its retries and is permanently `Failed` |
| `ScalingActive` | HPA condition — `True` means it can read metrics and act. Lab 25 |
| `maxSurge` / `maxUnavailable` | rolling-update budget: extra Pods allowed above desired / how many may be down. `users-api` uses `maxSurge: 1, maxUnavailable: 0` — never dip below full capacity |
| `terminationGracePeriodSeconds` | time between SIGTERM and SIGKILL. `postgres` uses 20s so it can shut down cleanly |

---

## 6. What this maps to in real life

### The topology is a standard 3-tier web system, shrunk

Nothing here is invented for teaching. It is the shape most web systems converge on:

| This cluster | AWS equivalent | Generic name |
|---|---|---|
| Ingress + ingress-nginx | ALB / CloudFront | edge, TLS termination, routing |
| `frontend-proxy` | ECS/EKS service behind the ALB | BFF / edge tier |
| `api-gateway` | API Gateway, or another service tier | gateway, fan-out, auth |
| `users-api`, `orders-api` | EKS Deployments | business microservices |
| `postgres` (StatefulSet + PVC) | RDS | primary datastore |
| `redis` | ElastiCache | cache / queue |
| `worker` | SQS consumer, Celery worker | async processing |
| `reconcile-orders` (CronJob) | EventBridge cron, Airflow DAG | batch reconciliation |

If you can debug this, the mental model transfers directly to a real cluster. What
changes is the blast radius, not the method.

### Every lab is a real incident class

These are not puzzles. Each one is something that has taken down real production
systems, repeatedly.

**Level 1 — scheduling (labs 01–05).** All five produce `Pending`, for five different
reasons.

- **01 / 02, insufficient CPU / memory** — someone raised a resource *request* in a
  Helm values file. The cluster had headroom in real usage but not in the sum of
  requests, and the next deploy simply never scheduled.
- **03, nodeSelector matches no node** — a node pool was relabelled during
  maintenance, or recreated without its labels. Workloads pinned to the old label
  silently stop scheduling.
- **04, taint without a toleration** — a node group was tainted to reserve it, and the
  workload that was supposed to run there never got the matching toleration.
- **05, affinity for a topology that does not exist** — a manifest copied between
  regions still requires an availability zone that this cluster does not have.

**Level 2 — services and configuration (labs 06–10).**

- **06, Service selector matches no Pods** — the classic. A one-character label typo.
  Nothing errors, no Pod is unhealthy, the Service simply has zero endpoints and every
  request fails. This is the outage that teaches people to run `kubectl get endpoints`
  first.
- **07 / 08, wrong `containerPort` / `targetPort`** — the app was moved from port 8080
  to 3000 and only one of the two places was updated.
- **09 / 10, missing Secret / ConfigMap key** — a key was renamed in a values file, or
  a Secret was recreated with different keys. Pods `CrashLoopBackOff` on startup, and
  the reason is one line in the logs.

**Level 3 — probes and networking (labs 11–15).**

- **11, readiness probe on a path that does not exist** — a health endpoint was moved
  from `/health` to `/healthz`. Pods run fine and are never added to the Service.
  Deploys hang forever.
- **12, liveness probe restarting a healthy container** — the probe checks a
  *downstream* dependency, so when the database is slow the probe fails and Kubernetes
  restarts your perfectly good service. A self-inflicted outage that amplifies the
  original one. This one is worth genuinely understanding.
- **13, startup budget shorter than real startup time** — the JVM/warmup got slower
  after a dependency upgrade, the startup probe budget did not, and now every Pod is
  killed just before it finishes booting.
- **14, DNS not resolving** — CoreDNS down, or its config broken. Everything breaks at
  once, which is confusing precisely because it is *too* broad to look like one
  service's fault.
- **15, NetworkPolicy silently dropping traffic** — a security team tightened
  policies; one legitimate path was not on the allow-list. No logs, no errors,
  just timeouts. Extremely common after a compliance push.

**Level 4 — storage, images, resources (labs 16–20).**

- **16 / 17, PVC Pending / no default StorageClass** — a cluster migration left the
  old StorageClass name behind, or the default annotation was lost. Stateful workloads
  will not start and the symptom shows on the *Pod*, two objects from the cause.
- **18, ImagePullBackOff** — a bad tag, a deleted image, or expired registry
  credentials. Often the first deploy after a registry migration.
- **19, initContainer never completes** — the thing it waits for is genuinely down, so
  the Pod waits forever. Correct behaviour, confusing symptom.
- **20, OOMKilled** — a memory leak shipped on a Friday. Pods restart every few
  minutes, latency spikes, and the restart count is the only clue.

**Level 5 — rollouts, nodes, incidents (labs 21–30).**

- **21, rollout stuck behind a readiness gate** — new Pods never become ready, so the
  Deployment correctly refuses to retire the old ones. The service is *up* the whole
  time, which is why nobody notices for hours that the deploy never landed.
- **22, roll back to last known good** — the skill of `kubectl rollout undo` under
  pressure, without making things worse.
- **23 / 24, broken Ingress / TLS Secret missing** — an Ingress pointing at a Service
  that was renamed; a certificate Secret that expired or was never created. External
  users see 404 or a TLS error while everything inside the cluster is perfectly
  healthy.
- **25, HPA cannot compute utilisation** — metrics-server is down, or someone removed
  the CPU *request*. Autoscaling silently stops, and you find out during a traffic
  spike.
- **26, Node NotReady** — a machine died at 3am. Which Pods moved, which did not, and
  why.
- **27, PDB blocks the drain** — a PodDisruptionBudget that permits zero disruptions.
  Your cluster upgrade hangs indefinitely, and `kubectl get pods` looks perfect. A
  very real cause of stalled maintenance windows.
- **28, StatefulSet update that never applies** — StatefulSets update Pod-by-Pod in
  order and stop at the first one that will not become ready. One wedged Pod freezes
  the entire rollout.
- **29, failure one layer below the service that is complaining** — `orders-api`
  reports errors; the cause is Redis. The art here is resisting the urge to debug the
  loudest component.
- **30, three independent faults at once** — a real incident. Fixing the first symptom
  reveals the second. This is what a production outage actually feels like, and why
  the Observe → Localize → Fix → **Verify** loop must be run to completion each time
  rather than in one heroic guess.

### Why the skills transfer

The diagnostic *order* is identical at any scale:

```
kubectl get pods -A                          what is unhealthy
kubectl describe pod <pod>                   why — read Events first
kubectl logs <pod> [--previous]              what the app said
kubectl get endpoints                        is traffic even reaching it
kubectl get events --sort-by=.lastTimestamp  what changed, and when
```

On three nodes or three hundred, a `Pending` Pod is still the scheduler explaining
itself in the events, and a Service with no endpoints is still a selector that matches
nothing. Scale changes the consequences, not the method.

### What this lab deliberately does not teach

Know the edges of your preparation, so an interview question does not surprise you.
Not covered here:

- **RBAC and multi-tenancy** in any depth — no Roles, RoleBindings or
  ServiceAccount-permission scenarios.
- **Real TLS and PKI** — [lab 24](../labs/24-wrong-tls) covers a *missing* TLS Secret,
  not certificate rotation, cert-manager, or expiry.
- **etcd backup and restore** — the single most important real cluster-admin skill,
  entirely absent.
- **Cluster upgrades** — [lab 27](../labs/27-pdb-blocks-drain) touches the drain
  mechanics, but not an actual version upgrade.
- **Service meshes** — no Istio, Linkerd, sidecars, or mTLS.
- **Multi-AZ, real hardware failure, or true HA control planes** — one control-plane
  node, on your laptop.
- **Replicated data stores** — `postgres` and `redis` are single replicas. No
  replication lag, no failover, no split-brain, no quorum.
- **Image building and supply chain** — deliberately, per Layer 4. No registries, no
  scanning, no signing.

---

## 7. A five-minute orientation walkthrough

Run these on a **green** cluster, before you break anything. The point is to learn
what normal looks like, so that abnormal stands out later. Every command here is
read-only.

```bash
# 1. The machines. Expect 3 nodes, all Ready, v1.31.0.
kubectl get nodes -o wide

# 2. Which node is the data node? Expect only k8s-lab-m03.
kubectl get nodes -l disktype=ssd

# 3. Everything running anywhere. Expect 27 Running (14 in kube-system,
#    1 ingress controller, 12 in shop), plus a few Completed Jobs.
#    Zero restarts on a fresh cluster.
kubectl get pods -A -o wide

# 4. The application, in one view: Deployments, StatefulSet, Services, Pods.
kubectl -n shop get all

# 5. The supporting objects. Expect 6 ConfigMaps (5 yours + kube-root-ca.crt),
#    2 Secrets, 1 bound PVC, 1 Ingress, 8 NetworkPolicies, 1 HPA, 2 PDBs.
kubectl -n shop get cm,secret,pvc,ing,netpol,hpa,pdb

# 6. Read one workload in full. Note the probes, the requests/limits,
#    and the env vars sourced from ConfigMap and Secret.
kubectl -n shop describe deploy api-gateway | head -40

# 7. THE most important habit. Every Service must have endpoints.
#    Expect: postgres 1, redis 1, users-api 2, orders-api 2,
#    api-gateway 3, frontend-proxy 2.
kubectl -n shop get endpoints

# 8. Actual resource usage. Compare with the *requests* in step 6 —
#    they are very different numbers, and that difference is labs 01-02.
kubectl top nodes
kubectl -n shop top pods

# 9. What has happened recently. On a healthy cluster: little or nothing.
kubectl get events -A --sort-by=.lastTimestamp | tail -20

# 10. The oracle. Expect "Baseline is GREEN." and exit code 0.
./scripts/verify.sh; echo "exit code: $?"
```

Two more worth knowing before you start:

```bash
# Walk the request path yourself, from inside the cluster.
kubectl -n shop run debug --rm -it --labels role=debug \
  --image=curlimages/curl:8.10.1 -- sh
#   then, inside:
#   curl -s http://frontend-proxy/users/
#   curl -s http://frontend-proxy/orders/
#   curl -s http://api-gateway/
#   exit

# Prove NetworkPolicy is really enforced: WITHOUT role=debug,
# this should time out rather than connect.
kubectl -n shop run nopolicy --rm -it --image=curlimages/curl:8.10.1 -- \
  curl -m 5 -s telnet://postgres:5432
```

That second one is worth doing once. It is the difference between believing your
firewall works and knowing it does.

---

## Where to go next

1. `./scripts/lab.sh list` — read all 30 titles to know what is coming.
2. `./scripts/lab.sh start 01` — start at the beginning; Level 1 builds the
   `describe`-and-read-the-events habit that everything else rests on.
3. Work the loop: **Observe → Localize → Root cause → Fix → Verify.** Say each step
   out loud, even alone. Especially alone.
4. `./scripts/lab.sh solution NN` — only *after* you have genuinely tried. The
   write-ups explain both the Kubernetes internals and what an interviewer is
   listening for.
5. When you can clear a random Level 5 lab without hints, `./scripts/lab.sh start 30`
   and handle three faults at once.
