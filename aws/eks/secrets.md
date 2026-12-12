# Secrets on EKS, by hand

The chart never holds a secret value. It reads three Kubernetes Secrets that you create before `helm install`. The [template's path](README.md) makes the first two with `generic/kubernetes/setup.sh`; this page is for making them yourself, for example with `values-microsoft-sign-in.yaml` or `values-collector.yaml`, or from AWS Secrets Manager. Each key is named exactly as the setting it holds, so `FOXTRAIL_DATABASE_URL` is both the key and the environment variable.

The commands below create them with `kubectl`. If you keep secrets in AWS Secrets Manager, see [From AWS Secrets Manager](#from-aws-secrets-manager) at the end.

Generate the database passwords with `openssl rand -hex 24`: hex passwords need no URL encoding. A password with other characters must be URL-encoded inside `FOXTRAIL_DATABASE_URL` and `DB_URL`.

```sh
kubectl create namespace foxtrail
```

## Foxtrail: Secret `foxtrail`

```sh
kubectl create secret generic foxtrail -n foxtrail \
  --from-literal=FOXTRAIL_DATABASE_URL='postgresql://foxtrail:<foxtrail password>@<database host>:5432/foxtrail?sslmode=require' \
  --from-literal=FOXTRAIL_SESSION_SECRET="$(openssl rand -base64 48)" \
  --from-literal=FOXTRAIL_LICENSE_KEY="$(cat license.key)" \
  --from-file=FOXTRAIL_GITHUB_APP_PRIVATE_KEY=github-app.pem \
  --from-literal=FOXTRAIL_INITIAL_ADMIN_PASSWORD='<one-time password>'
```

| Key | Needed | What it is |
| --- | --- | --- |
| `FOXTRAIL_DATABASE_URL` | yes | The `foxtrail` role's connection URL, with `sslmode=require`. |
| `FOXTRAIL_SESSION_SECRET` | yes | A long random value. It signs cookies and protects the connection values Foxtrail stores. Changing it signs everyone out and means entering every connection again. Back it up. |
| `FOXTRAIL_LICENSE_KEY` | yes | Your Foxtrail license key. |
| `FOXTRAIL_GITHUB_APP_PRIVATE_KEY` | yes | The GitHub App's private key, the whole `.pem` file. |
| `FOXTRAIL_INITIAL_ADMIN_PASSWORD` | first start, password sign-in | A one-time password for the first administrator, changed at first sign-in. You may remove it afterwards. |
| `FOXTRAIL_OIDC_CLIENT_SECRET` | Microsoft sign-in | The Entra app registration's client secret. |
| `FOXTRAIL_GITHUB_WEBHOOK_SECRET` | no | The GitHub App's webhook secret. Without it, webhook deliveries are acknowledged and dropped. |
| `FOXTRAIL_MODEL_API_KEY` | no | A model provider key for the drafting jobs. An administrator can also enter one on Integrations. |

With `values-microsoft-sign-in.yaml`, leave out `FOXTRAIL_INITIAL_ADMIN_PASSWORD` and add `FOXTRAIL_OIDC_CLIENT_SECRET`. To add an optional key later, recreate the Secret with it and restart Foxtrail:

```sh
kubectl rollout restart -n foxtrail deploy/foxtrail
```

## DevLake: Secret `foxtrail-devlake`

```sh
kubectl create secret generic foxtrail-devlake -n foxtrail \
  --from-literal=DB_URL='postgres://foxtrail_devlake:<devlake password>@<database host>:5432/foxtrail?sslmode=require&search_path=devlake' \
  --from-literal=ENCRYPTION_SECRET="$(openssl rand -base64 2000 | tr -dc 'A-Z' | fold -w 128 | head -n 1)"
```

`ENCRYPTION_SECRET` encrypts the tool tokens DevLake stores (GitHub, Jira, Jenkins, PagerDuty). Set it once, back it up, and never change it: with another value, DevLake cannot read the tokens it stored.

## Collector: Secret `foxtrail-collector`

Only with `values-collector.yaml`. Create the ingestion token in Foxtrail first (Integrations > Agent telemetry), so this comes after the first start. Until it exists, the Collector pod waits for the Secret.

```sh
kubectl create secret generic foxtrail-collector -n foxtrail \
  --from-literal=FOXTRAIL_OTEL_TOKEN='<ingestion token from Foxtrail>' \
  --from-literal=DD_API_KEY='<Datadog API key>'
```

With `collector.config: newrelic`, use `NEW_RELIC_LICENSE_KEY` instead of `DD_API_KEY`. With `collector.config: foxtrail`, only `FOXTRAIL_OTEL_TOKEN`.

## From AWS Secrets Manager

If you run the [External Secrets Operator](https://external-secrets.io/), keep one JSON secret per Secret in AWS Secrets Manager, with the keys above as its JSON keys, and let the operator create the Kubernetes Secret. An example for Foxtrail's Secret (it assumes a `ClusterSecretStore` named `aws-secrets-manager` that you already run):

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: foxtrail
  namespace: foxtrail
spec:
  refreshInterval: 1h
  secretStoreRef:
    kind: ClusterSecretStore
    name: aws-secrets-manager
  target:
    name: foxtrail
  dataFrom:
    - extract:
        key: acme/foxtrail
```

The same pattern makes `foxtrail-devlake` and `foxtrail-collector`. The other common choice is the [Secrets Store CSI driver](https://secrets-store-csi-driver.sigs.k8s.io/) with its AWS provider, set to sync the values into a Kubernetes Secret, since the chart reads Secrets as environment variables.

A Secret change reaches Foxtrail only when its pod restarts.
