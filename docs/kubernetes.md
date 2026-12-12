# Install on Kubernetes

Install Foxtrail with the Helm chart in `charts/foxtrail` on any Kubernetes 1.30 or later with amd64 nodes. Check [Prerequisites](prerequisites.md) first. For the shortest path, the [generic/kubernetes](../generic/kubernetes/) template has a values file to fill in and a script that makes the Secrets; this page explains every step and option.

The cluster needs an ingress controller (such as ingress-nginx, Traefik or your cloud's) and a StorageClass with ReadWriteOnce volumes. Without an ingress controller, set `ingress.enabled: false` and route to the Service `foxtrail` on port 8000 yourself.

Run the commands from the root of this repository, with Helm 3 or 4.

## 1. Create the database

See [Database setup](database.md).

## 2. Create the Secrets

The chart reads secret settings from Kubernetes Secrets, each key named as the setting.

```sh
kubectl create namespace foxtrail

kubectl create secret generic foxtrail -n foxtrail \
  --from-literal=FOXTRAIL_DATABASE_URL='postgresql://foxtrail:<foxtrail password>@<database host>:5432/foxtrail?sslmode=require' \
  --from-literal=FOXTRAIL_SESSION_SECRET="$(openssl rand -base64 48)" \
  --from-literal=FOXTRAIL_LICENSE_KEY="$(cat license.key)" \
  --from-file=FOXTRAIL_GITHUB_APP_PRIVATE_KEY=github-app.pem \
  --from-literal=FOXTRAIL_INITIAL_ADMIN_PASSWORD='<one-time password>'

kubectl create secret generic foxtrail-devlake -n foxtrail \
  --from-literal=DB_URL='postgres://foxtrail_devlake:<devlake password>@<database host>:5432/foxtrail?sslmode=require&search_path=devlake' \
  --from-literal=ENCRYPTION_SECRET="$(openssl rand -base64 2000 | tr -dc 'A-Z' | fold -w 128 | head -n 1)"
```

Optional keys, such as `FOXTRAIL_GITHUB_WEBHOOK_SECRET`, are in the [Configuration reference](configuration.md). With Microsoft sign-in, use `FOXTRAIL_OIDC_CLIENT_SECRET` instead of `FOXTRAIL_INITIAL_ADMIN_PASSWORD`. To add a key later, recreate the Secret and run `kubectl rollout restart -n foxtrail deploy/foxtrail`.

> **Back up `FOXTRAIL_SESSION_SECRET` and `ENCRYPTION_SECRET`.** Changing either one means entering every stored connection and tool token again.

To fill them from a secret store, use the [External Secrets Operator](https://external-secrets.io/) or the [Secrets Store CSI driver](https://secrets-store-csi-driver.sigs.k8s.io/) synced into a Secret, with the same keys.

## 3. Write a values file

Save this as `my-values.yaml` and adapt it:

```yaml
# small, medium or large: see SIZES.md.
size: small

publicUrl: https://foxtrail.acme.example.com

github:
  appId: "123456"

initialAdmin:
  email: platform-admin@acme.example.com

ingress:
  # Your ingress class. Empty: the cluster's default class.
  className: nginx
  # With cert-manager: it creates the Secret named below.
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
  # The TLS Secret for publicUrl's host. Empty: TLS ends in front of the ingress.
  tlsSecretName: foxtrail-tls

persistence:
  # A ReadWriteOnce StorageClass. Empty: the cluster's default.
  storageClass: ""
```

On EKS, GKE or AKS with the cloud's own ingress controller, set `ingress.preset` to `aws-alb`, `gke` or `azure-app-routing` instead of the class and annotations: the chart writes that controller's settings (see the comments in `charts/foxtrail/values.yaml`).

For TLS, pick one:

- **cert-manager:** set its issuer annotation and `tlsSecretName`, as above.
- **An existing certificate:** create the Secret with `kubectl create secret tls foxtrail-tls -n foxtrail --cert=tls.crt --key=tls.key`, set `tlsSecretName`, and leave out the annotation.
- **A load balancer in front that ends TLS:** leave `tlsSecretName` empty.

For Microsoft sign-in, set `auth.mode: microsoft`, `auth.oidc.issuer` and `auth.oidc.clientId`. Every value is described in `charts/foxtrail/values.yaml`. To check your file, run `helm template foxtrail ./charts/foxtrail -f my-values.yaml`.

## 4. Install

```sh
helm install foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml
```

The first start migrates the database before Foxtrail serves, which can take up to 15 minutes.

## 5. Point DNS at the ingress

Point a DNS record for your host name at the ingress address:

```sh
kubectl get ingress -n foxtrail foxtrail
```

## Check it worked

```sh
kubectl rollout status -n foxtrail deploy/foxtrail --timeout=15m
curl -fsS https://foxtrail.acme.example.com/healthz
```

Open your address, sign in as the initial administrator with the one-time password, and set a new one. Add repositories on **Code > Repositories**.

If it doesn't work, read `kubectl logs -n foxtrail deploy/foxtrail -c foxtrail` and see [Troubleshooting](troubleshooting.md).

## Next steps

- In Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations), [give people access](https://docs.foxtrail.tech/administration/users-and-roles), and have each engineer [set up their AI tool](https://docs.foxtrail.tech/get-started/connect-claude-code).
- [Send agent telemetry](agent-telemetry.md), optionally with the chart's Collector (`collector.enabled: true`).
- Read [Upgrades, health checks and backups](operations.md) before your first upgrade.
