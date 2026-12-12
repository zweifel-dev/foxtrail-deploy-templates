# Foxtrail on any Kubernetes

The Helm chart on a cluster you already run: k3s, OpenShift, Rancher, on-premises, or a cloud cluster where you'd rather manage the pieces yourself. On EKS, AKS or GKE, the cloud's own template in this catalog also creates the database and the certificate.

| You need | |
| --- | --- |
| Kubernetes 1.30 or later | amd64 nodes with room for your [size](../../SIZES.md) |
| An ingress controller | ingress-nginx, Traefik or another; cert-manager if it should issue the certificate |
| A ReadWriteOnce StorageClass | for `/data` |
| PostgreSQL 16 | any provider; its administrator's user and password are enough. Or none, for a small install (below) |
| Helm 3 or 4, kubectl, openssl | on your machine |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## 1. Fill in `values.yaml`

Set `size`, `publicUrl`, `github.appId`, `initialAdmin.email` and the ingress lines. Every other setting is described in [`charts/foxtrail/values.yaml`](../../charts/foxtrail/values.yaml).

## 2. Create the Secrets

From this folder, with your license key, the GitHub App's private key, and your PostgreSQL 16 server's administrator:

```sh
DATABASE_ADMIN_PASSWORD='<admin password>' ./setup.sh \
  --license-key license.key --github-app-key github-app.pem \
  --database-host db.acme.example.com --database-admin-user postgres
```

`setup.sh` generates the database role passwords, the session secret, DevLake's encryption secret and a one-time administrator password, and prints the password. Running it again keeps what it generated. With `--database-host`, set `databaseInit.enabled: true` in `values.yaml` (it is already there): Foxtrail then creates its database and roles on that server before it starts.

Two other ways, instead of `--database-host`:

- **Roles already made** with [Database setup](../../docs/database.md): give `--database-url` and `--devlake-database-url`, and set `databaseInit.enabled: false`.
- **No database server**, for a small install: `--in-cluster-postgres` runs PostgreSQL 16 in the namespace and fills in the URLs. Set `databaseInit.enabled: false`. Back up its volume, or move to a managed database later.

## 3. Install

```sh
helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml
```

The first start migrates the database before Foxtrail serves, which can take up to 15 minutes.

## 4. Point DNS at the ingress

```sh
kubectl get ingress -n foxtrail foxtrail
```

Add a DNS record for your host at that address.

## 5. Sign in

```sh
kubectl rollout status -n foxtrail deploy/foxtrail --timeout=15m
```

Open your address and sign in as the initial administrator with the password `setup.sh` printed. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations) and [give people access](https://foxtrail.tech/docs/administration/users-and-roles).

## Change the size later

Change `size` in `values.yaml` and run `helm upgrade foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml`. Foxtrail restarts once. A larger size asks for a larger `/data` volume; that works when the StorageClass allows volume expansion (`allowVolumeExpansion: true`).

More: [Install on Kubernetes](../../docs/kubernetes.md) (every option), [Upgrades, health checks and backups](../../docs/operations.md), [Troubleshooting](../../docs/troubleshooting.md).
