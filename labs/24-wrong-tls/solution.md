# Lab 24: TLS enabled with a Secret that does not exist

## Symptom
HTTP → 308 redirect to HTTPS. HTTPS → served with
`Kubernetes Ingress Controller Fake Certificate`, so every client rejects it.

## Investigation
```bash
kubectl -n shop get ingress shop -o jsonpath='{.spec.tls}' | jq .
# [{"hosts":["shop.local"],"secretName":"shop-tls"}]
kubectl -n shop get secret shop-tls
# Error from server (NotFound)
```

The controller logs say it out loud:
```bash
kubectl -n ingress-nginx logs deploy/ingress-nginx-controller --tail=50 | grep -i ssl
```
```
ssl certificate "shop/shop-tls" does not exist, using default certificate
```

Observe both symptoms from inside the cluster:
```bash
kubectl -n shop run debug --rm -it --labels role=debug --image=curlimages/curl:8.10.1 -- sh
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: shop.local' \
  http://ingress-nginx-controller.ingress-nginx.svc.cluster.local/         # 308
curl -sk -o /dev/null -w '%{http_code}\n' -H 'Host: shop.local' \
  --resolve shop.local:443:<controller-ip> https://shop.local/             # 200 only with -k
```

## Root cause
`spec.tls` references `shop-tls`, which was never created. ingress-nginx does
not fail the Ingress — it falls back to its self-signed default certificate.
Combined with `force-ssl-redirect`, HTTP is pushed to an HTTPS endpoint that no
client will trust. Fail-open on the certificate is what makes this confusing:
the Ingress reports as healthy.

## Fix
Create the Secret (self-signed here; a real cluster would use cert-manager):
```bash
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /tmp/tls.key -out /tmp/tls.crt \
  -subj "/CN=shop.local" -addext "subjectAltName=DNS:shop.local"
kubectl -n shop create secret tls shop-tls --cert=/tmp/tls.crt --key=/tmp/tls.key
```
Or back out the change until the certificate is ready:
```bash
kubectl -n shop patch ingress shop --type=json \
  -p '[{"op":"remove","path":"/spec/tls"},
       {"op":"remove","path":"/metadata/annotations/nginx.ingress.kubernetes.io~1force-ssl-redirect"}]'
```

## What the interviewer is listening for
- "Fake Certificate" is a specific, recognisable string — you should know it
  means *the referenced TLS Secret is missing or unreadable*, not that TLS is
  misconfigured in general.
- You know the Secret must be type `kubernetes.io/tls`, live in the **same
  namespace as the Ingress**, and that a cert whose SAN does not cover the host
  produces a different browser error than a missing Secret.
- You separate the two independent symptoms (redirect from the annotation,
  cert error from the missing Secret) rather than treating them as one bug.
- You mention rollback as a legitimate first move when TLS is half-deployed.
