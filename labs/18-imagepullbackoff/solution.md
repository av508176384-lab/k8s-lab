# Lab 18: ImagePullBackOff

## Symptom
Rollout stuck; new pod in `ErrImagePull` then `ImagePullBackOff`. Old pods still
serving, so no outage — just a blocked release.

## Investigation
```bash
kubectl -n shop get pods -l app=users-api
kubectl -n shop describe pod <pod> | sed -n '/Events/,$p'
```
```
Failed to pull image "python:3.11-alpin3": not found
Back-off pulling image "python:3.11-alpin3"
```

```bash
kubectl -n shop get deploy users-api -o jsonpath='{.spec.template.spec.containers[0].image}'
```

## Root cause
Typo in the tag: `alpin3` instead of `alpine`. The registry returns "not found"
and the kubelet backs off with exponential delay.

## Fix
```bash
kubectl -n shop set image deployment/users-api users-api=python:3.11-alpine
kubectl -n shop rollout status deployment/users-api
```

## What the interviewer is listening for
You should be able to split the causes by what the Events actually say, because
they are different problems with different owners:

| Event text | Cause |
|---|---|
| `not found` / `manifest unknown` | wrong image name or tag |
| `unauthorized` / `authentication required` | missing or wrong `imagePullSecrets` |
| `no such host` / i/o timeout | registry unreachable, DNS, egress firewall |
| `denied` on a private repo | credentials valid but lack pull rights |
| pull works elsewhere, fails on one node | node-level credential or proxy issue |

- You know `imagePullPolicy: IfNotPresent` can mask this when the image is
  cached on some nodes, producing a pod that works on node A and fails on node B.
- You mention that `:latest` defaults to `imagePullPolicy: Always`, which is how
  a working deployment breaks with no manifest change at all.
