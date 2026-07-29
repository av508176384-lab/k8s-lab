# Lab 23: Ingress points at a Service that does not exist

## Symptom
503 from outside, fully healthy inside. The split tells you the fault is at the
edge — between the ingress controller and the Service — not in the app.

## Investigation
```bash
kubectl -n shop describe ingress shop
```
```
Rules:
  Host        Path  Backends
  shop.local  /     frontend-proxy-v2:80 (<error: endpoints "frontend-proxy-v2" not found>)
```

`describe ingress` resolves backends for you — that inline error is the answer.
Confirm and check the controller's own view:
```bash
kubectl -n shop get svc                       # there is frontend-proxy, no -v2
kubectl -n ingress-nginx logs deploy/ingress-nginx-controller --tail=30
```

## Root cause
Both ingress rules were repointed at `frontend-proxy-v2`, a Service that was
never created (a canary rollout that only got half applied). nginx has no
upstream for the host and returns its default 503.

## Fix
```bash
kubectl apply -f k8s/base/70-ingress.yaml
kubectl -n shop describe ingress shop | grep -A4 Rules
```

## What the interviewer is listening for
- You use "works inside, fails outside" to localise to the edge before touching
  anything. That single observation eliminates the app, the Services and the CNI.
- You know `describe ingress` reports unresolvable backends inline — much faster
  than reading the YAML.
- You can list the other common edge failures and how they differ:
  wrong or missing `ingressClassName` (ingress never picked up, `ADDRESS` stays
  empty), wrong `pathType`, a backend port name that does not exist on the
  Service, or the Ingress living in a different namespace from its Service.
- 503 from the controller means "no healthy upstream"; 502 means "upstream
  answered badly"; 404 usually means host/path did not match any rule.
