# Lab 02: Pending — insufficient memory

## Symptom
A surge pod for `orders-api` stays Pending forever; the rollout does not finish.

## Investigation
```bash
kubectl -n shop get pods -l app=orders-api -o wide
kubectl -n shop describe pod <pending-pod> | sed -n '/Events/,$p'
```

```
0/3 nodes are available: 3 Insufficient memory.
```

```bash
kubectl describe node k8s-lab-m02 | grep -A8 "Allocated resources"
```

## Root cause
The memory **request** was set to `24Gi`. Nodes have ~2.4Gi allocatable, so no
node can satisfy it. Same class of bug as Lab 01 but on a different resource —
the giveaway is which resource the Events name.

## Fix
```bash
kubectl -n shop set resources deployment/orders-api \
  --requests=memory=64Mi --limits=memory=128Mi
kubectl -n shop rollout status deployment/orders-api
```

## What the interviewer is listening for
- You do not assume "Pending == not enough CPU"; you read which resource.
- You know `kubectl describe node` shows requests, not live usage, and that
  `kubectl top node` is the one that shows usage.
- Bonus: mention that requests too *low* cause a different class of incident
  (noisy neighbours, OOMKill) — Lab 20 covers that side.
