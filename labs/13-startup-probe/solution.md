# Lab 13: Startup probe budget shorter than the real startup time

## Symptom
`users-api` pods restart in a loop, always after roughly the same interval.
`CrashLoopBackOff` eventually. Application logs show a clean start, no errors.

## Investigation
```bash
kubectl -n shop describe pod <pod> | sed -n '/Events/,$p'
```
```
Startup probe failed: HTTP probe failed with statuscode: 503
Container users-api failed startup probe, will be restarted
```

Do the arithmetic on the probe budget:
```bash
kubectl -n shop get deploy users-api \
  -o jsonpath='{.spec.template.spec.containers[0].startupProbe}' | jq .
# periodSeconds: 2, failureThreshold: 30  ->  60s budget
kubectl -n shop get deploy users-api -o jsonpath='{..env}' | jq '.[]|select(.name=="STARTUP_DELAY_SECONDS")'
# 300s of warm-up
```

## Root cause
The startup probe allows `periodSeconds × failureThreshold` = 2 × 30 = **60
seconds**. Startup now takes 300s. The kubelet kills the container at 60s, every
time — so the app never gets far enough to succeed.

## Fix
Either shorten startup or widen the budget. Both are legitimate; say which and why:
```bash
# make the budget match reality (failureThreshold 180 x 2s = 360s)
kubectl -n shop patch deployment users-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"users-api","startupProbe":{"httpGet":{"path":"/startupz","port":"http"},
   "periodSeconds":2,"failureThreshold":180}}]}}}}'
# or remove the artificial delay
kubectl -n shop set env deployment/users-api STARTUP_DELAY_SECONDS-
```

## What the interviewer is listening for
- You compute the budget out loud rather than eyeballing it.
- You explain what a startup probe is *for*: it suspends liveness and readiness
  until it succeeds, so slow-starting apps do not need an inflated
  `initialDelaySeconds` on liveness that also delays real failure detection.
- "Restarts at a consistent interval" points at a probe; "restarts at varying
  times under load" points at OOM or a real crash.
