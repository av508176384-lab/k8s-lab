# Lab 15: NetworkPolicy silently dropping traffic

## Symptom
Everything looks healthy — pods Ready, Endpoints populated, backends answer
when curled from a debug pod — yet the gateway gets **timeouts** to both APIs.

## Investigation
The "healthy everywhere, timeout in between" shape is the NetworkPolicy
signature. A dropped packet has no error to report, so it times out rather than
being refused:
```bash
kubectl -n shop get networkpolicy
```
```
default-deny-ingress, allow-ingress-controller-to-frontend,
allow-frontend-to-gateway, allow-clients-to-postgres,
allow-clients-to-redis, allow-debug-pods, allow-kubelet-probes
```

`allow-gateway-to-apis` is gone. Prove the drop from the right source pod —
this is the part people skip:
```bash
# from the gateway (should fail)
kubectl -n shop exec deploy/api-gateway -- \
  timeout 5 wget -qO- http://users-api/ ; echo "exit=$?"

# from a debug pod (allowed by allow-debug-pods, so it succeeds and proves
# the backend is fine)
kubectl -n shop run debug --rm -it --labels role=debug \
  --image=curlimages/curl:8.10.1 -- curl -m 5 http://users-api/
```

The contradiction between those two results *is* the diagnosis: the difference
is the source pod's labels, and only policy cares about those.

## Root cause
`default-deny-ingress` denies all ingress in the namespace; the companion policy
that allowed `app=api-gateway` → `users-api`/`orders-api` on 8080 was deleted.

## Fix
```bash
kubectl apply -f k8s/base/90-networkpolicies.yaml
kubectl -n shop describe networkpolicy allow-gateway-to-apis
```

## What the interviewer is listening for
- **Timeout, not refused** → packets are being dropped → policy or routing.
- You test from the actual client pod, not from a convenient debug pod, because
  policy decisions depend on the source's labels and namespace.
- You know policies are additive allow-lists with no deny rules and no ordering:
  a pod is restricted the moment *any* policy selects it, and the union of all
  matching policies is what is permitted.
- You mention that this only reproduces on a CNI that enforces policy — on a
  cluster without enforcement the same manifests would be decorative.
