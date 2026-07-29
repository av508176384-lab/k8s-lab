# Lab 06: Service selector matches no pods

## Symptom
`/users/` → 502, `/orders/` → 200. Pods are Running and Ready, and the
users-api logs show **no requests arriving**. Traffic is being dropped before
it reaches the pod.

## Investigation
The "healthy pods + no traffic" combination points at Service wiring:
```bash
kubectl -n shop get endpoints users-api        # <none>
kubectl -n shop describe svc users-api         # Selector: app=user-api
kubectl -n shop get pods -l app=users-api --show-labels
```

An empty Endpoints list with Ready pods means the selector does not match.

## Root cause
`svc/users-api` selects `app=user-api` (singular) while the pods are labelled
`app=users-api`. Kubernetes does not validate that a selector matches anything —
an empty Service is a legal Service.

## Fix
```bash
kubectl -n shop patch svc users-api -p '{"spec":{"selector":{"app":"users-api"}}}'
kubectl -n shop get endpoints users-api
```

## What the interviewer is listening for
- `kubectl get endpoints` (or `endpointslices`) is your second command after
  `describe svc` — it is the single fastest way to split "Service problem" from
  "pod problem".
- You articulate the rule: **Endpoints empty → label/selector mismatch or no
  Ready pods.** Here pods are Ready, so it is the selector.
- You note the proxy returned 502 rather than a DNS error, which tells you the
  Service object exists and resolves — only its backend set is empty.
