# Lab 11: Readiness probe points at a path that does not exist

## Symptom
Pods Running but `0/2 READY`. Curling the pod IP by hand works. Endpoints are
empty, so the Service returns 502.

## Investigation
```bash
kubectl -n shop get pods -l app=users-api          # READY 0/1, not restarting
kubectl -n shop describe pod <pod> | sed -n '/Events/,$p'
```

```
Readiness probe failed: HTTP probe failed with statuscode: 404
```

Status code 404, not "connection refused" — the server is up and answering, it
just does not serve that path:
```bash
kubectl -n shop get deploy users-api \
  -o jsonpath='{.spec.template.spec.containers[0].readinessProbe}' | jq .
kubectl -n shop exec deploy/users-api -- \
  python3 -c "import urllib.request;print(urllib.request.urlopen('http://localhost:8080/ready').read())"
```

## Root cause
The readiness probe was pointed at `/readyz`; the app serves `/ready`. Readiness
failing removes the pod from Endpoints, which is why the Service 502s while the
pod itself is perfectly healthy.

**Not restarting** is the key discriminator: a failing *liveness* probe restarts
the container, a failing *readiness* probe only removes it from load balancing.

## Fix
```bash
kubectl -n shop patch deployment users-api -p '{"spec":{"template":{"spec":{"containers":[
  {"name":"users-api","readinessProbe":{"httpGet":{"path":"/ready","port":"http"}}}]}}}}'
```

## What the interviewer is listening for
- You read the **status code** in the probe failure message and reason from it:
  404 = wrong path, connection refused = wrong port, timeout = network/slow app.
- You state the readiness-vs-liveness consequence difference without prompting.
- You connect "0 endpoints" to "502 at the proxy" as one causal chain.
