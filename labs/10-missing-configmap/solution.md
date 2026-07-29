# Lab 10: ConfigMap key renamed out from under a Deployment

## Symptom
After a `rollout restart`, new `users-api` pods sit in
`CreateContainerConfigError`. The old pods had been running happily for hours.

## Investigation
```bash
kubectl -n shop describe pod <pod> | sed -n '/Events/,$p'
```
```
Error: couldn't find key DB_HOST in ConfigMap shop/app-config
```

```bash
kubectl -n shop get cm app-config -o jsonpath='{.data}' | jq 'keys'
# ["DATABASE_HOST","DB_PORT","LOG_LEVEL","REDIS_HOST","REDIS_PORT"]
```

## Root cause
`DB_HOST` was renamed to `DATABASE_HOST` in the ConfigMap, but the Deployment
still asks for `DB_HOST` via `configMapKeyRef`.

The important detail: **editing a ConfigMap does not restart anything.** Pods
that mount it as env keep their old values until they are recreated. The bomb
was armed at edit time and went off at the next restart — which is why the
change and the incident look unrelated in the timeline.

## Fix
```bash
kubectl -n shop patch configmap app-config --type=json \
  -p '[{"op":"add","path":"/data/DB_HOST","value":"postgres.shop.svc.cluster.local"},
       {"op":"remove","path":"/data/DATABASE_HOST"}]'
kubectl -n shop rollout status deployment/users-api
```

Note `worker` references the same key and would have failed on its next restart
too — worth checking before you close the incident:
```bash
kubectl -n shop get deploy -o json | jq -r '.items[] | select(
  .. | objects | select(.configMapKeyRef?.key == "DB_HOST")) | .metadata.name'
```

## What the interviewer is listening for
- You explain the delayed-detonation property of ConfigMap edits, and why
  "nothing changed today" from the reporter is unreliable.
- You know env-var refs are resolved once at container creation, whereas a
  ConfigMap **volume** mount does update in place (with kubelet sync delay).
- You look for *other* consumers of the key before declaring the fix complete.
