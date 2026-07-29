# Lab 14: DNS name that does not resolve

## Symptom
`users-api` Running, never Ready, `/users/` 502. PostgreSQL is demonstrably
healthy and `worker` (which uses the same database) is fine.

## Investigation
This time the app tells you directly — look at the readiness payload, not just
the probe result:
```bash
kubectl -n shop logs -l app=users-api --tail=20
kubectl -n shop exec deploy/users-api -- \
  python3 -c "import urllib.request;print(urllib.request.urlopen('http://localhost:8080/ready').read())"
```
```
"detail": "dns lookup failed: [Errno -2] Name does not resolve"
```

Reproduce the lookup from inside the pod's DNS context:
```bash
kubectl -n shop run debug --rm -it --labels role=debug --image=busybox:1.36 -- sh
nslookup postgres.shop.svc.cluster.local     # resolves
nslookup postgres.shop.svc.cluster.lokal     # NXDOMAIN
```

Then find where that string comes from:
```bash
kubectl -n shop get cm app-config -o jsonpath='{.data.DB_HOST}'
```

## Root cause
`DB_HOST` in the `app-config` ConfigMap was typo'd to `...cluster.lokal`.
`users-api` builds `DEPENDENCIES` from `$(DB_HOST):$(DB_PORT)`, so its readiness
check resolves a name that does not exist. `worker` is unaffected only because
it has not been restarted since the edit — it will break on its next restart.

## Fix
```bash
kubectl -n shop patch configmap app-config --type=json \
  -p '[{"op":"replace","path":"/data/DB_HOST","value":"postgres.shop.svc.cluster.local"}]'
kubectl -n shop rollout restart deployment/users-api
```

## What the interviewer is listening for
- You separate "name does not resolve" (DNS/config) from "connection refused"
  (wrong port) from "timeout" (NetworkPolicy/routing). Three different failures,
  three different next steps.
- You know the Service DNS format `<svc>.<ns>.svc.cluster.local` and that a
  short name works only inside the same namespace, via the `search` list in
  `/etc/resolv.conf`.
- If DNS were broken *globally* you would check CoreDNS itself:
  `kubectl -n kube-system get pods -l k8s-app=kube-dns` and its logs. Here only
  one name fails, which rules that out immediately.
- You flag `worker` as a latent second failure before closing the ticket.
