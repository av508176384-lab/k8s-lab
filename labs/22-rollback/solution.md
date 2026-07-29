# Lab 22: Roll back to the last known good revision

## Symptom
New `orders-api` pods `CrashLoopBackOff` immediately. The ask is explicitly
**restore service first**, investigate later.

## Investigation
Enough to know it is the new revision and not the environment:
```bash
kubectl -n shop get pods -l app=orders-api
kubectl -n shop logs <crashing-pod>
```
```
[orders-api] FATAL missing required environment variables: SESSION_SECRET
[orders-api] check the ConfigMap / Secret referenced by this pod
```

Now look at what shipped:
```bash
kubectl -n shop rollout history deployment/orders-api
kubectl -n shop rollout history deployment/orders-api --revision=3
kubectl -n shop rollout history deployment/orders-api --revision=2
```

## Root cause
Revision 3 added `SESSION_SECRET` to `REQUIRED_ENV` without adding the variable
itself, so the app exits 1 during startup.

## Fix
```bash
kubectl -n shop rollout undo deployment/orders-api                # previous revision
# or explicitly, when the previous one is also suspect:
kubectl -n shop rollout undo deployment/orders-api --to-revision=2
kubectl -n shop rollout status deployment/orders-api
```

## What the interviewer is listening for
- You separate **mitigation** from **root cause** and do mitigation first when
  the ticket says so. Saying that out loud is the point of this lab.
- You inspect `rollout history --revision=N` before undoing, rather than blindly
  reverting one step — the previous revision may also be bad.
- You know `rollout undo` creates a *new* revision rather than deleting history,
  and that history depth is `revisionHistoryLimit` (default 10).
- Honest caveat worth volunteering: `rollout undo` only reverts the Deployment
  spec. If the bad change was in a ConfigMap or Secret, undo will not touch it
  and the rollback appears to do nothing.
