# Lab 08: Service targetPort points at a port nobody listens on

## Symptom
`/orders/` → 502 while pods are Ready **and** Endpoints are populated. This is
the case that fools dashboards: endpoint count looks healthy.

## Investigation
```bash
kubectl -n shop get endpoints orders-api
```
```
NAME         ENDPOINTS
orders-api   10.244.1.7:9090,10.244.2.9:9090
```

The endpoint *port* is the tell — 9090, not 8080:
```bash
kubectl -n shop describe svc orders-api        # Port 80 -> TargetPort 9090
kubectl -n shop get pod -l app=orders-api -o jsonpath='{.items[0].spec.containers[0].ports}'
```

Prove it end to end from a debug pod:
```bash
kubectl -n shop run debug --rm -it --labels role=debug \
  --image=curlimages/curl:8.10.1 -- sh
curl -sv http://orders-api/          # 502 / refused
curl -s http://<pod-ip>:8080/        # works
```

## Root cause
`targetPort` was changed to `9090`. Endpoints are still created (kube-proxy does
not verify anything is listening), so the Service looks healthy while every
connection is refused.

## Fix
```bash
kubectl -n shop patch svc orders-api --type=json \
  -p '[{"op":"replace","path":"/spec/ports/0/targetPort","value":"http"}]'
```

## What the interviewer is listening for
- You read the **port** in the Endpoints output, not just the count.
- You can state the difference: `port` = the Service's own port,
  `targetPort` = the container port traffic is forwarded to, `nodePort` = the
  port on every node for NodePort/LoadBalancer types.
- You prefer a named `targetPort` because it stays correct when the container
  port moves.
