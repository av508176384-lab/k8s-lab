# Lab 27: PodDisruptionBudget blocks the drain

## Symptom
`kubectl drain` loops forever on:
```
error when evicting pod "api-gateway-...": Cannot evict pod as it would
violate the pod's disruption budget.
```
The node is already cordoned, so it is taking no new work while contributing
nothing — the worst of both states.

## Investigation
```bash
kubectl -n shop get pdb
```
```
NAME          MIN AVAILABLE   ALLOWED DISRUPTIONS
api-gateway   3               0
users-api     1               1
```

`ALLOWED DISRUPTIONS: 0` is the whole diagnosis. Find out why:
```bash
kubectl -n shop get deploy api-gateway      # 3 replicas
kubectl -n shop describe pdb api-gateway    # minAvailable: 3
kubectl -n shop get hpa api-gateway         # minReplicas: 3
```

## Root cause
The PDB requires `minAvailable: 3` and the deployment runs exactly 3 replicas.
Evicting any pod would leave 2 < 3, so the eviction API refuses every request.

The trap is the second half: **you cannot fix this by scaling up**, because the
HPA owns the replica count. `kubectl scale --replicas=4` is reverted within
seconds — the HPA sees CPU well under target and scales back to its
`minReplicas: 3` floor. Two controllers with overlapping authority produce a
deadlock that neither object shows on its own.

## Fix
Either relax the budget to leave headroom:
```bash
kubectl -n shop patch pdb api-gateway -p '{"spec":{"minAvailable":2}}'
kubectl -n shop get pdb api-gateway          # ALLOWED DISRUPTIONS: 1
```
or raise the HPA floor so there is genuinely a spare replica:
```bash
kubectl -n shop patch hpa api-gateway -p '{"spec":{"minReplicas":4}}'
```
Then drain, and remember the last step:
```bash
# use kubectl's own --timeout; macOS has no `timeout` command
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data --timeout=60s
kubectl uncordon <node>
```

## What the interviewer is listening for
- You read `ALLOWED DISRUPTIONS` first and treat 0 as the answer, not a symptom.
- You do **not** reach for `--disable-eviction` or deleting the PDB. Say why:
  that bypasses the safety property the PDB exists to enforce and can take the
  service to zero capacity.
- You notice the HPA owns `replicas`, so `kubectl scale` is not a durable fix
  here. Spotting which controller owns a field — and that a manual edit to it
  will be silently reverted — is the transferable lesson.
- You know PDBs constrain **voluntary** disruptions only (drain, eviction API).
  A node crash, an OOM kill or a `kubectl delete pod` ignores them entirely —
  which is why a PDB is not an availability guarantee.
- You flag that a cordoned node is itself an incident: capacity is gone but the
  node still counts as present. Always `uncordon` when maintenance ends.
- `minAvailable` as a percentage behaves differently from an absolute during
  scale events — worth mentioning as the more robust choice here.
