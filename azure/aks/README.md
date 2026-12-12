# Foxtrail on Azure Kubernetes Service (AKS)

For an AKS cluster you already run with the application routing add-on (managed NGINX). Terraform creates PostgreSQL 16 in the cluster's VNet and a Key Vault for the TLS certificate; the [Helm chart](../../charts/foxtrail/) runs Foxtrail. Without a cluster, use [azure/container-apps](../container-apps/) or [azure/vm](../vm/).

| You need | |
| --- | --- |
| An AKS cluster | Kubernetes 1.30 or later, amd64 nodes with room for your [size](../../SIZES.md), and the application routing add-on (`az aks approuting enable`) |
| The cluster's VNet | its resource id, and a free `/28` (or larger) range in it for the database |
| Azure rights | Owner, or Contributor and User Access Administrator, on the subscription: Terraform assigns Key Vault roles, locks the database and adds a subnet to the VNet |
| A TLS certificate | for your host name, as a `.pfx` or a `.pem` with its key, or a certificate authority connected to Key Vault |
| Tools | Terraform 1.9 or later, Azure CLI, kubectl, Helm 3 or 4, openssl |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## What it creates per size

| | small | medium | large |
| --- | --- | --- | --- |
| Azure Database for PostgreSQL Flexible Server 16 | `B_Standard_B2ms` (2 vCPU, 8 GiB, Burstable), 64 GiB, one zone | `GP_Standard_D2ds_v5` (2 vCPU, 8 GiB), 128 GiB, standby in a second zone | `GP_Standard_D4ds_v5` (4 vCPU, 16 GiB), 256 GiB, standby in a second zone |
| In every size | 7 days of backups, private access only, TLS required, a delete lock; a delegated subnet and a private DNS zone in the cluster's VNet; a Key Vault (RBAC, purge protection) | | |
| Pods (the chart) | as in [SIZES.md](../../SIZES.md) | | |
| Approximate monthly cost, database compute | $99 | see the [pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/) | see the [pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/) |

Approximate eastus list prices, December 2026, from the [Azure Retail Prices API](https://prices.azure.com/api/retail/prices) (Flexible Server Burstable B2ms, $0.136 an hour, 730 hours). Database storage and backups, Key Vault and the cluster itself are extra: see [PostgreSQL Flexible Server pricing](https://azure.microsoft.com/en-us/pricing/details/postgresql/flexible-server/). A zone-redundant standby bills its compute and storage a second time.

Every number can be overridden on its own (`database_sku_name`, `database_storage_mb`, `database_high_availability`); `variables.tf` describes them. Burstable servers have no standby.

## 1. Fill in two files

Copy `terraform.tfvars.example` to `terraform.tfvars` and set the size, the cluster and its VNet. Find the VNet with:

```sh
az aks show -g acme-aks-rg -n acme-aks --query "agentPoolProfiles[0].vnetSubnetId" -o tsv
```

(the part before `/subnets/`). A cluster on the VNet AKS made for you has it in the node resource group (`az aks show ... --query nodeResourceGroup`).

In `values.yaml`, set `size` (the same), `publicUrl`, `github.appId` and `initialAdmin.email`.

## 2. Apply

```sh
terraform init
terraform apply
```

The state holds the database administrator's password. Keep it in a protected remote backend, such as an `azurerm` backend in a storage account only your platform team can read.

## 3. Put your secrets and certificate in the Key Vault

From the folder with `license.key` and `github-app.pem`, run what `terraform output -raw put_secrets` prints:

```sh
az keyvault secret set --vault-name <vault> --name foxtrail-license-key --file license.key
az keyvault secret set --vault-name <vault> --name foxtrail-github-app-private-key --file github-app.pem
```

Terraform never holds these two. The vault keeps the copy of record; `setup.sh` reads the same files in step 4. If a command fails with `Forbidden`, wait a minute: a new role assignment takes a moment to reach Key Vault.

Then put the TLS certificate for your host in the vault as `foxtrail-tls`:

```sh
az keyvault certificate import --vault-name <vault> --name foxtrail-tls --file foxtrail-tls.pfx
```

Or let Key Vault request it from a certificate authority you connected as an issuer (DigiCert or GlobalSign): `az keyvault certificate create --vault-name <vault> --name foxtrail-tls --policy @policy.json`, with your issuer and host name in the policy.

## 4. Install

Run what `terraform output -raw next_steps` prints, from this folder. It:

- lets the add-on read certificates from the vault (`az aks approuting update --enable-kv --attach-kv <vault id>`),
- names the certificate's URI for `ingress.azure.keyVaultCertificateUri` in `values.yaml` (the `certificate_uri` output),
- runs [`setup.sh`](../../generic/kubernetes/) with the database's host and administrator, which creates the Kubernetes Secrets and generates the role passwords,
- runs `helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml`.

With `databaseInit.enabled: true`, Foxtrail creates its database and roles before it starts. The first start migrates the database, which can take up to 15 minutes.

## 5. Point DNS at the ingress and sign in

```sh
kubectl get ingress -n foxtrail foxtrail
```

Add an A record for your host at that address. When `kubectl rollout status -n foxtrail deploy/foxtrail --timeout=15m` finishes, open your address and sign in as the initial administrator with the password `setup.sh` printed. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations) and [give people access](https://foxtrail.tech/docs/administration/users-and-roles).

## Change size later

Change `size` in `terraform.tfvars` and `values.yaml`, run `terraform apply`, then `helm upgrade foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml`. The database restarts once when its compute changes; its storage can grow but never shrink. From `small` to `medium`, the server moves from Burstable to General Purpose and gains a standby.

## Upgrade

Follow [Upgrades, health checks and backups](../../docs/operations.md): note the time first (point-in-time restore goes back 7 days), then `helm upgrade` with the newer chart. When you renew the certificate, import it again under the same name.

## Delete

Two protections are on:

- **The database has a delete lock.** Set `deletion_protection = false`, run `terraform apply`, then `terraform destroy`. Deleting the server deletes its backups.
- **The Key Vault has purge protection.** `terraform destroy` soft-deletes it; Azure keeps it, and its secrets, for 90 days.

Run `helm uninstall foxtrail -n foxtrail` first. The `/data` volume belongs to the cluster: delete its PersistentVolumeClaim if you no longer need it.

More: [Install on Kubernetes](../../docs/kubernetes.md), [Troubleshooting](../../docs/troubleshooting.md).
