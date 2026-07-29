# Lab 28: StatefulSet update that never applies

## Symptom
The StatefulSet spec has the new image. The running pod still has the old one.
Nothing errors, nothing is Pending, no events.

## Investigation
Compare desired vs actual — the spec and the pod disagree:
```bash
kubectl -n shop get statefulset postgres -o jsonpath='{.spec.template.spec.containers[0].image}'
# postgres:16.4-alpine
kubectl -n shop get pod postgres-0 -o jsonpath='{.spec.containers[0].image}'
# postgres:16-alpine
```

The StatefulSet status names the mechanism:
```bash
kubectl -n shop get statefulset postgres -o json | \
  jq '{updateStrategy:.spec.updateStrategy, current:.status.currentRevision,
       update:.status.updateRevision, updated:.status.updatedReplicas}'
```
```json
{ "updateStrategy": {"type": "OnDelete"},
  "current": "postgres-6c4f...", "update": "postgres-7b91...", "updated": 0 }
```

`currentRevision != updateRevision` with `updatedReplicas: 0` = a new revision
exists and no pod is running it.

## Root cause
`updateStrategy.type` is `OnDelete`. With that strategy the controller updates
the *spec* but never touches running pods — the operator is expected to delete
each pod manually, at a time of their choosing. It is deliberate behaviour for
databases, and it silently swallows updates if nobody knows it is set.

## Fix
Either honour the strategy and roll the pod yourself:
```bash
kubectl -n shop delete pod postgres-0
kubectl -n shop rollout status statefulset/postgres
```
Or switch back to automatic rolling updates:
```bash
kubectl -n shop patch statefulset postgres -p \
  '{"spec":{"updateStrategy":{"type":"RollingUpdate"}}}'
```

## What the interviewer is listening for
- You compare the controller spec against the actual pod spec instead of
  trusting `apply` output. "CI is green" only means the API accepted the object.
- You know `currentRevision` vs `updateRevision` is the StatefulSet equivalent
  of a Deployment's two ReplicaSets.
- You can explain StatefulSet update semantics: `RollingUpdate` goes in reverse
  ordinal order, one pod at a time, waiting for Ready; `partition: N` updates
  only ordinals ≥ N (canary); `OnDelete` updates nothing automatically.
- You recognise the class of bug: "no error, no effect" almost always means a
  controller is behaving as configured, not that something is broken.
