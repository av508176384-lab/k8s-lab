# Lab 20: OOMKilled

## Symptom
`CrashLoopBackOff` with very fast restarts. Logs stop abruptly with no error —
the classic signature of a process that was killed rather than one that failed.

## Investigation
```bash
kubectl -n shop get pods -l app=users-api
kubectl -n shop describe pod <pod>
```
```
Last State:     Terminated
  Reason:       OOMKilled
  Exit Code:    137
```

`kubectl logs --previous` shows a normal log that just stops — no traceback,
because SIGKILL gives the process no chance to write one.

Compare the limit with actual usage:
```bash
kubectl -n shop get deploy users-api \
  -o jsonpath='{.spec.template.spec.containers[0].resources}'    # limit 128Mi
kubectl -n shop top pod -l app=users-api                          # climbing fast
kubectl -n shop get deploy users-api -o jsonpath='{..env}' | jq '.[]|select(.name|test("MEMORY"))'
```

## Root cause
`MEMORY_LEAK_MB_PER_SEC=40` makes the app allocate 40 MiB every second against a
128 MiB limit. The kernel OOM killer terminates the container in a few seconds,
every time.

## Fix
```bash
kubectl -n shop set env deployment/users-api MEMORY_LEAK_MB_PER_SEC-
```
Raising the limit would only lengthen the interval between kills — worth saying
out loud, because "just give it more memory" is the tempting wrong answer when
the real problem is unbounded growth.

## What the interviewer is listening for
- `Reason: OOMKilled` and exit 137 in `describe`, not guesswork from the logs.
- You check `Last State` on the *previous* container; the current one may look fine.
- You explain memory limits are enforced by the kernel cgroup and are not
  graceful: no SIGTERM, no shutdown hook, no stack trace. CPU limits throttle;
  memory limits kill.
- You reason about whether to raise the limit or fix the leak, and say how you
  would tell the difference (does usage plateau or grow without bound?).
- Bonus: a container can be OOMKilled while the *node* has plenty of free memory —
  the cgroup limit is what binds. Node-level pressure produces Evicted pods instead.
