# Nb Kubernetes Troubleshooting Master Plan

## Goal

Train for production troubleshooting interviews where you receive
terminal access to a Kubernetes cluster and must identify and fix issues
step by step.

## Debugging Philosophy

Never start by reading YAML.

Always follow:

1.  Observe
2.  Localize
3.  Find root cause
4.  Fix
5.  Verify
6.  Continue to the next issue

## Universal Command Order

``` bash
kubectl get pods -A
kubectl describe pod <pod>
kubectl logs <pod>
kubectl get svc
kubectl describe svc <service>
kubectl get endpoints
kubectl get pvc
kubectl get nodes --show-labels
kubectl describe node <node>
kubectl get events --sort-by=.lastTimestamp
```

## Common Failure Types

### Pending

Possible causes: - Insufficient CPU - Insufficient memory - NodeSelector
mismatch - Node Affinity - Taints / Tolerations - Unbound PVC -
Scheduler restrictions

Primary command:

kubectl describe pod

Read the Events section first.

------------------------------------------------------------------------

### CrashLoopBackOff

Commands:

kubectl logs POD kubectl describe pod POD

Common causes: - Cannot connect to database - Missing Secret - Wrong
ConfigMap - Wrong environment variable - Application crash

------------------------------------------------------------------------

### ImagePullBackOff

Check: - Image name - Registry - imagePullSecret - Authentication

------------------------------------------------------------------------

### Service problems

Check:

kubectl describe svc kubectl get endpoints

If Endpoints = none

Check selectors against Pod labels.

------------------------------------------------------------------------

### Networking

Check:

kubectl exec nslookup curl NetworkPolicy

------------------------------------------------------------------------

### Storage

Check:

kubectl get pvc kubectl describe pvc

------------------------------------------------------------------------

### Resources

Check:

kubectl top nodes kubectl describe node

------------------------------------------------------------------------

## 30-Lab Roadmap

Level 1 1. Pending (CPU) 2. Pending (Memory) 3. Wrong NodeSelector 4.
Wrong Toleration 5. Wrong Affinity

Level 2 6. Wrong Service selector 7. Wrong containerPort 8. Wrong
targetPort 9. Missing Secret 10. Missing ConfigMap

Level 3 11. Readiness probe 12. Liveness probe 13. Startup probe 14. DNS
failure 15. NetworkPolicy

Level 4 16. PVC pending 17. StorageClass 18. ImagePullBackOff 19.
InitContainer failure 20. OOMKilled

Level 5 21. Deployment rollout 22. Rollback 23. Broken Ingress 24. Wrong
TLS 25. HPA issue 26. Node NotReady 27. Evicted Pods 28. StatefulSet
issue 29. Multi-service dependency 30. Full production incident chain

## Interview Rule

Never guess.

Explain every step aloud:

"I observe..." "My hypothesis..." "I'll verify it with..." "The output
confirms..." "Now I'll fix it..."

## Future Chat Continuation

If this document is uploaded into a new conversation:

Continue acting as my Kubernetes interviewer and mentor. We are
preparing specifically for Nebius production troubleshooting interviews.
Teach by practical broken-cluster scenarios only. Increase difficulty
gradually. Do not give answers immediately; let me investigate first.
After each lab explain both Kubernetes internals and interview
expectations.
