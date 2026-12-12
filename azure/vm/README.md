# Foxtrail on one Azure VM

The cheapest way to run Foxtrail on Azure, for the `small` and `medium` [sizes](../../SIZES.md). Terraform creates an Ubuntu VM that installs itself with [generic/docker-vm](../../generic/docker-vm/) once your two secrets are in Key Vault, with a data disk for every Docker volume, a daily backup, a static IP and, optionally, a managed PostgreSQL. For `large`, use [azure/container-apps](../container-apps/) or [azure/aks](../aks/).

| You need | |
| --- | --- |
| An Azure subscription | with quota for the VM size of your size (Dsv5 family) |
| Azure rights | Owner, or Contributor and User Access Administrator: Terraform assigns Key Vault and VM roles |
| A DNS name | where you can add an A record. Ports 80 and 443 stay open to the internet for Let's Encrypt |
| Tools | Terraform 1.9 or later, Azure CLI |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## What it creates per size

| | small | medium |
| --- | --- | --- |
| VM, Ubuntu 24.04 LTS | `Standard_D4s_v5` (4 vCPU, 16 GiB) | `Standard_D8s_v5` (8 vCPU, 32 GiB) |
| Data disk at `/var/lib/docker` (Premium SSD) | 256 GiB | 512 GiB |
| PostgreSQL 16 (`database`) | on the VM, dumped nightly (`on_vm`) | Azure Database for PostgreSQL Flexible Server `GP_Standard_D2ds_v5` (2 vCPU, 8 GiB), 128 GiB, standby in a second zone (`managed`) |
| Approximate monthly cost, compute | $140 | $280 for the VM, plus the database: see the [pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/) |

In every size: a 64 GiB Premium SSD OS disk, a static public IP, a network security group with only 80 and 443 open, a daily backup of the VM kept 7 days (Recovery Services vault), a Key Vault (RBAC, purge protection) and Microsoft Entra sign-in on the VM. With `database = "managed"`: 7 days of database backups, private access only, TLS required and a delete lock. `small` with `database = "managed"` gets `B_Standard_B2ms` (2 vCPU, 8 GiB, Burstable), 64 GiB, one zone.

Approximate eastus list prices, December 2026, from the [Azure Retail Prices API](https://prices.azure.com/api/retail/prices), 730 hours a month: `Standard_D4s_v5` $0.192 and `Standard_D8s_v5` $0.384 an hour (Linux, pay as you go), Flexible Server Burstable B2ms $0.136 an hour. Disks, the IP, backup storage and the managed database's General Purpose compute and storage are extra: see [Linux VM](https://azure.microsoft.com/en-us/pricing/details/virtual-machines/linux/), [Managed Disks](https://azure.microsoft.com/en-us/pricing/details/managed-disks/), [Azure Backup](https://azure.microsoft.com/en-us/pricing/details/backup/) and [PostgreSQL Flexible Server](https://azure.microsoft.com/en-us/pricing/details/postgresql/flexible-server/) pricing. Premium SSDs are billed by tier, so 256 and 512 GiB cost the same as the 150 and 350 GiB in [SIZES.md](../../SIZES.md).

Every number can be overridden on its own (`vm_size`, `data_disk_gib`, `database`, `database_sku_name` and others in `variables.tf`).

## 1. Fill in `terraform.tfvars`

Copy `terraform.tfvars.example` to `terraform.tfvars` and set the size, `public_url`, `github_app_id` and `initial_admin_email`. To use your own network, set `create_network = false` with `vm_subnet_id` (and `vnet_id` and a delegated `database_subnet_id` for a managed database).

## 2. Apply

```sh
terraform init
terraform apply
```

The state holds the generated passwords. Keep it in a protected remote backend, such as an `azurerm` backend in a storage account only your platform team can read. If the apply stops with `403` and `ForbiddenByRbac` on a Key Vault secret, run it again: a new role assignment takes a minute or two to reach Key Vault.

## 3. Put your two secrets in the Key Vault

From the folder with `license.key` and `github-app.pem`, run what `terraform output -raw put_secrets` prints:

```sh
az keyvault secret set --vault-name <vault> --name foxtrail-license-key --file license.key
az keyvault secret set --vault-name <vault> --name foxtrail-github-app-private-key --file github-app.pem
```

Terraform never holds these two. The VM checks every minute, with its own managed identity, which may read only this vault. Once both are there, it runs `install.sh`, which generates every other password and secret on the VM.

## 4. Point DNS at the VM

Add an A record for your host at `terraform output -raw public_ip`. Caddy gets a Let's Encrypt certificate once the record resolves.

## 5. Sign in

Watch the install, without SSH:

```sh
eval "$(terraform output -raw progress)"
```

The first start migrates the database, which can take up to 15 minutes. Then open your address and sign in as the initial administrator. Their one-time password: `eval "$(terraform output -raw initial_admin_password)"`. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations) and [give people access](https://docs.foxtrail.tech/administration/users-and-roles).

## Get on the VM

Port 22 is closed to the internet. Two ways in:

- **Run a command** with `az vm run-command invoke -g <group> -n foxtrail --command-id RunShellScript --scripts "foxtrail-compose ps"`. It needs no network path.
- **A shell through Azure Bastion** (Standard SKU, created by you): `az network bastion ssh --name <bastion> --resource-group <group> --target-resource-id <vm id> --auth-type AAD`. Terraform installs Microsoft Entra sign-in on the VM and gives you the Virtual Machine Administrator Login role. Without `admin_ssh_public_key`, the local user `foxtrail` has a generated password (`terraform output -raw admin_password`).

The day-to-day commands are in [generic/docker-vm](../../generic/docker-vm/README.md#day-to-day).

## Change size later

Change `size` in `terraform.tfvars` and run `terraform apply`. The VM restarts with the new size. A larger data disk needs one more command to grow its file system:

```sh
az vm run-command invoke -g <group> -n foxtrail --command-id RunShellScript \
  --scripts 'resize2fs "$(findmnt -no SOURCE /var/lib/docker)"'
```

From `small` to `medium`, `database` changes from `on_vm` to `managed` unless you set it. Terraform would then create a managed server the VM doesn't use. Set `database = "on_vm"` to keep the database on the VM; moving it is a dump and restore ([Database setup](../../docs/database.md)), then `install.sh --database-host`.

## Upgrade

1. Take a backup first: `az backup protection backup-now -g <group> --vault-name foxtrail-backup --container-name <vm> --item-name <vm> --backup-management-type AzureIaasVM`, or wait for the nightly one.
2. Check out the new tag and run the bootstrap again, which runs `install.sh` (it keeps your settings):

   ```sh
   az vm run-command invoke -g <group> -n foxtrail --command-id RunShellScript \
     --scripts 'cd /opt/foxtrail && git fetch --tags && git checkout v<new> && systemctl restart foxtrail-bootstrap'
   ```

3. Set `templates_ref` to the same tag in `terraform.tfvars`, so a rebuilt VM uses it. Terraform doesn't change a running VM's start-up script: that would replace the VM and its OS disk, where `/opt/foxtrail/compose/.env` keeps the generated secrets.

## Backups

The daily backup covers the whole VM: the OS disk with `/opt/foxtrail/compose/.env` (the session secret and DevLake's encryption secret) and the data disk with every Docker volume. With PostgreSQL on the VM, `install.sh` also dumps it nightly to `/var/backups/foxtrail`. A managed database has its own 7 days of point-in-time restore.

## Delete

Three protections are on:

- **A managed database has a delete lock.** Set `deletion_protection = false`, run `terraform apply`, then `terraform destroy`.
- **The Key Vault has purge protection.** `terraform destroy` soft-deletes it; Azure keeps it, and its secrets, for 90 days.
- **Backups are soft-deleted.** `terraform destroy` stops the VM's backup and deletes its recovery points, which Azure keeps for 14 more days. Until then the Recovery Services vault can't be deleted, so the destroy stops there. Run it again after 14 days, or delete the soft-deleted items in the portal.

More: [Upgrades, health checks and backups](../../docs/operations.md), [Troubleshooting](../../docs/troubleshooting.md).
