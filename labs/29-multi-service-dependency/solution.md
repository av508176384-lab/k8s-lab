# Lab 29: Failure one layer below the service that is complaining

## Symptom
`/orders/` 502, `/users/` fine. `orders-api` Running but 0 Ready. Redis pods
themselves are healthy. The team that owns the failing service changed nothing —
and they are telling the truth.

## Investigation
Do not stop at orders-api. Ask *why* readiness fails:
```bash
kubectl -n shop get pods -l app=orders-api        # Running, 0/1 READY
kubectl -n shop describe pod <pod> | grep -A3 Readiness
kubectl -n shop exec <pod> -- \
  python3 -c "import urllib.request;print(urllib.request.urlopen('http://localhost:8080/ready').read())"
```
```
"redis.shop.svc.cluster.local:6379": {"ok": false, "detail": "connect failed: Connection refused"}
```

The dependency is the suspect, so move down a layer:
```bash
kubectl -n shop get pods -l app=redis             # Running 1/1, healthy
kubectl -n shop get endpoints redis               # <none>   <-- here
kubectl -n shop describe svc redis                # Selector: app=redis-primary
kubectl -n shop get pods -l app=redis --show-labels
```

## Root cause
`svc/redis` selects `app=redis-primary`; the pods are labelled `app=redis`. The
Service has no endpoints, so connections are refused. `orders-api` readiness
depends on Redis, so its pods never go Ready, so `svc/orders-api` has no
endpoints either, so the gateway returns 502.

One selector typo, three layers of symptom. The reason "nobody deployed" is true
is that the change was made to a Service the orders team does not own.

## Fix
```bash
kubectl -n shop patch svc redis -p '{"spec":{"selector":{"app":"redis"}}}'
kubectl -n shop get endpoints redis
kubectl -n shop rollout status deployment/orders-api
```

## What the interviewer is listening for
- You walk the dependency graph **downwards** from the symptom instead of
  staying at the layer that reported it. Say the chain out loud:
  502 → orders-api not Ready → readiness needs Redis → Redis Service empty.
- You use the fact that `/users/` still works to bound the blast radius: shared
  infrastructure (ingress, gateway, DNS, CNI) is exonerated immediately.
- You treat "we changed nothing" as information about *ownership boundaries*,
  not as an untruth to argue with.
- You verify the fix at every layer you diagnosed, not just the top one.
