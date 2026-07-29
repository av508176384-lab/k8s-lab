# Lab 04: Pending — taint without a matching toleration

## Symptom
`postgres-0` is Pending. `users-api` and `worker` degrade behind it, because
their readiness depends on the database being reachable.

## Investigation
Start at the pod that is actually broken, not at the ones complaining:
```bash
kubectl -n shop get pods            # postgres-0 Pending, others NotReady
kubectl -n shop describe pod postgres-0 | sed -n '/Events/,$p'
```

```
0/3 nodes are available: 1 node(s) had untolerated taint {dedicated: database},
2 node(s) didn't match Pod's node affinity/selector.
```

Read that message carefully — it explains **all three** nodes:
```bash
kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints
kubectl get nodes -L disktype
```

## Root cause
`postgres` has `nodeSelector: disktype=ssd`, which limits it to one node. That
node was tainted `dedicated=database:NoSchedule` during maintenance and the
StatefulSet has no matching toleration. The two remaining nodes are excluded by
the nodeSelector. Both constraints together leave zero candidates.

## Fix
Remove the taint, or give the workload the toleration it is supposed to have:
```bash
kubectl taint node <data-node> dedicated-
# or, the intended design:
kubectl -n shop patch statefulset postgres -p '{"spec":{"template":{"spec":{"tolerations":[
  {"key":"dedicated","operator":"Equal","value":"database","effect":"NoSchedule"}]}}}}'
```

## What the interviewer is listening for
- You treat the multi-clause scheduler message as a checklist, not noise.
- You go to the *root* pod (postgres) instead of debugging the symptoms
  (users-api NotReady). Localise before you fix.
- You know `NoSchedule` blocks new placement but does not evict running pods —
  which is why this only appeared after the pod was recreated. `NoExecute`
  would have evicted it immediately.
