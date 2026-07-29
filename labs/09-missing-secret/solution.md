# Lab 09: Secret key does not exist

## Symptom
New `orders-api` pod is stuck in `CreateContainerConfigError`.
`kubectl logs` fails with "container ... is waiting to start" — there is no
container yet, so there are no logs.

## Investigation
```bash
kubectl -n shop get pods -l app=orders-api
kubectl -n shop describe pod <pod> | sed -n '/Events/,$p'
```

```
Error: couldn't find key API_KEY_V2 in Secret shop/api-keys
```

Check what the Secret actually holds:
```bash
kubectl -n shop get secret api-keys -o jsonpath='{.data}' | jq 'keys'
kubectl -n shop get deploy orders-api -o jsonpath='{.spec.template.spec.containers[0].env}' | jq .
```

## Root cause
The deployment references `secretKeyRef.key: API_KEY_V2`, but `api-keys` only
contains `API_KEY`. The rotation changed the reference and not the Secret (or
vice versa).

## Fix
Point at the key that exists, or add the new key to the Secret:
```bash
kubectl -n shop patch deployment orders-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"orders-api","env":[{"name":"API_KEY","valueFrom":{"secretKeyRef":
  {"name":"api-keys","key":"API_KEY"}}}]}]}}}}'
```

## What the interviewer is listening for
- You recognise `CreateContainerConfigError` as **kubelet could not build the
  container spec** — env/volume references — and not an application fault.
  It is a pre-start failure, so absent logs are expected, not suspicious.
- You distinguish it from `CrashLoopBackOff` (container started, then exited).
- You inspect Secret **keys**, not values, and know `-o jsonpath='{.data}'`
  returns base64 — no need to decode just to list keys.
- Bonus: a missing whole Secret gives a different message
  (`secret "x" not found`) and `optional: true` would let the pod start without it.
