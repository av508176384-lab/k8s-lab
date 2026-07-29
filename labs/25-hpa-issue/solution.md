# Lab 25: HPA cannot compute utilisation

## Symptom
HPA never scales. `kubectl top` works, so metrics-server is fine.

## Investigation
```bash
kubectl -n shop get hpa
# TARGETS: cpu: <unknown>/70%
kubectl -n shop describe hpa api-gateway | sed -n '/Conditions/,$p'
```
```
ScalingActive  False  FailedGetResourceMetric
  failed to get cpu utilization: did not receive metrics for targeted pods
  (pods might be unready)
```

**This message is misleading and you should not trust it.** It blames unready
pods; the pods are Ready. Verify that claim before acting on it, then look at
the one input the HPA needs and metrics-server does not:
```bash
kubectl -n shop get pods -l app=api-gateway     # all 1/1 Ready — message is wrong
kubectl -n shop get deploy api-gateway \
  -o jsonpath='{.spec.template.spec.containers[0].resources}'
# {"limits":{"cpu":"300m","memory":"128Mi"}}      <- no requests
kubectl -n shop top pods -l app=api-gateway       # metrics exist
```

## Root cause
A `Resource` metric of type `Utilization` is a **percentage of the CPU
request**. With no request there is no denominator, so the HPA cannot compute a
ratio and refuses to scale at all — it does not fall back to absolute usage.

## Fix
```bash
kubectl -n shop set resources deployment/api-gateway \
  --requests=cpu=50m,memory=32Mi --limits=cpu=300m,memory=128Mi
kubectl -n shop get hpa api-gateway -w
```

## What the interviewer is listening for
- Your first HPA command is `describe hpa` and you go straight to Conditions:
  `AbleToScale`, `ScalingActive`, `ScalingLimited`.
- You **check the error message's claim instead of believing it**. "pods might
  be unready" is a guess by the controller, and here it is wrong. Confirming
  pods are Ready is what redirects you to the missing request. Treating an error
  string as a diagnosis rather than a hypothesis is the trap in this lab.
- You distinguish the failure modes, because they look identical in `get hpa`:
  no metrics-server at all, metrics-server present but no CPU **request**
  (this lab), a `scaleTargetRef` naming a workload that does not exist, or
  `ScalingLimited=True` because `maxReplicas` is already reached.
- You know `Utilization` needs requests but `AverageValue` does not — a valid
  alternative fix.
- Bonus: HPA and a hardcoded `replicas` in Git fight each other; that is the
  other classic "it will not scale" cause.
