# Foxtrail on one Compute Engine VM

One Google Cloud VM running Foxtrail with Docker Compose ([generic/docker-vm](../../generic/docker-vm/README.md)), made by Terraform together with its disk snapshots, a static address, firewall rules and, if you want it, Cloud SQL. It's the cheapest production path on Google Cloud, for the small and medium [sizes](../../SIZES.md). For large, or to avoid looking after a machine, use [gcp/gke](../gke/README.md) on GKE Autopilot.

| You need | |
| --- | --- |
| A Google Cloud project | with billing on, and permissions to create VMs, networks, service accounts, IAM bindings, secrets and Cloud SQL instances (for example Owner) |
| Terraform 1.9 or later and gcloud | on your machine, with `gcloud auth application-default login` done |
| A DNS name | for Foxtrail, such as `foxtrail.acme.example.com`, where you can add an A record |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## What it creates per size

- A VM running Ubuntu 24.04 LTS (amd64) with a 30 GB boot disk, its own service account, Shielded VM on, and OS Login.
- A data disk (balanced persistent disk) mounted at `/var/lib/docker` before Docker is installed, so every Docker volume lives on it: `/data` (git mirrors and the search index) and, when the database runs on the VM, PostgreSQL.
- A daily snapshot schedule for both disks, 7 snapshots kept, kept after a disk is deleted.
- A static external IP, a firewall rule for 80 and 443 from `allowed_cidrs` (default: anywhere, which Let's Encrypt needs) and one for SSH from Identity-Aware Proxy's range `35.235.240.0/20` only. DevLake and PostgreSQL are never opened.
- A VPC network and subnet (`create_network = true`, the default), or your own (`network`, `subnetwork`).
- Secret Manager: empty `foxtrail-license-key` and `foxtrail-github-app-key` for your two values, and `foxtrail-settings` with the passwords and secrets Terraform generates. The VM's service account may read only these three.
- With `database = "managed"`: Cloud SQL for PostgreSQL 16 (Enterprise edition, private IP only, TLS required, daily backups kept 7 days with point-in-time recovery, deletion protection) and private services access on the created network.

| Size | VM | Data disk | Database by default | Approximate monthly cost |
| --- | --- | --- | --- | --- |
| `small` | `e2-standard-4` (4 vCPU, 16 GiB) | 150 GB | on the VM | $120; $209 with `database = "managed"` |
| `medium` | `e2-standard-8` (8 vCPU, 32 GiB) | 350 GB | Cloud SQL `db-custom-2-8192` (2 vCPU, 8 GiB), standby in a second zone, 100 GB | $474; $237 with `database = "on_vm"` |
| `large` | not offered: use [gcp/gke](../gke/README.md) | | | |

With `database = "managed"` on small, Cloud SQL is `db-custom-2-4096` (2 vCPU, 4 GiB) in one zone with 50 GB.

The cost is approximate: us-central1 list prices, December 2026, 730 hours a month, without discounts. It adds the VM ([VM pricing](https://cloud.google.com/compute/vm-instance-pricing): e2-standard-4 $0.134 an hour, e2-standard-8 $0.268), the boot and data disks at $0.10 per GiB ([Disk pricing](https://cloud.google.com/compute/disks-image-pricing)), the static IP in use at $0.005 an hour ([Network pricing](https://cloud.google.com/vpc/network-pricing)) and Cloud SQL ([Cloud SQL pricing](https://cloud.google.com/sql/pricing): small $89, medium $236). Not included: snapshot storage ($0.05 per GiB a month of changed blocks), Cloud SQL backup storage ($0.08 per GiB a month) and network egress.

## 1. Fill in `terraform.tfvars`

```sh
cp terraform.tfvars.example terraform.tfvars
```

Set `project_id`, `region`, `size`, `public_url`, `github_app_id` and `initial_admin_email`. Every other input is described in `variables.tf`: `database` chooses where PostgreSQL runs, and each number that `size` sets can be overridden on its own, such as `data_disk_size_gb`.

Terraform state holds the generated passwords and secrets. Keep it in a protected remote backend, such as a Cloud Storage bucket with versioning and access limited to the people who run Terraform.

## 2. Apply

```sh
terraform init
terraform apply
```

The VM starts, formats and mounts its data disk, clones this repository at `templates_ref` (default `v0.2.0`) into `/opt/foxtrail`, and waits for your two secrets.

## 3. Put your two secrets in Secret Manager

With `license.key` and `github-app.pem` in this folder (the commands are also in `terraform output put_secrets`):

```sh
gcloud secrets versions add foxtrail-license-key --project acme-prod --data-file license.key
gcloud secrets versions add foxtrail-github-app-key --project acme-prod --data-file github-app.pem
```

Within a minute, the VM's `foxtrail-bootstrap` service picks them up, writes the generated settings into `/opt/foxtrail/compose/.env`, and runs `install.sh`: Docker, Foxtrail, DevLake, Caddy with a Let's Encrypt certificate, and either PostgreSQL on the VM with a nightly dump or the database and roles on Cloud SQL. To follow it:

```sh
gcloud compute ssh foxtrail --project acme-prod --zone us-central1-a --tunnel-through-iap -- sudo journalctl -fu foxtrail-bootstrap
```

SSH through Identity-Aware Proxy needs the IAP-secured Tunnel User role and an OS Login role (Compute OS Admin Login for `sudo`) on the project.

## 4. Point DNS at the VM

Add an A record for your host at the `public_ip` output. Caddy gets the certificate once the record resolves; until then HTTPS fails. The first start migrates the database, which can take up to 15 minutes.

## 5. Sign in

Open your address and sign in as `initial_admin_email` with the one-time password from `terraform output -raw initial_admin_password`. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations) and [give people access](https://docs.foxtrail.tech/administration/users-and-roles).

Day-to-day commands on the VM (`sudo foxtrail-compose ps`, `logs app`) are in [generic/docker-vm](../../generic/docker-vm/README.md#day-to-day).

## Backups

- **The data disk** (Docker volumes: `/data` and, on the VM, PostgreSQL) and **the boot disk** (`/opt/foxtrail` and the nightly dumps in `/var/backups/foxtrail`) are snapshotted daily, 7 kept. A snapshot taken while PostgreSQL runs is crash-consistent: PostgreSQL recovers from it as after a power cut. The nightly `pg_dump` is the cleaner copy.
- **Cloud SQL**, when managed: daily backups, 7 kept, with point-in-time recovery over 7 days.
- **The session secret and DevLake's encryption secret** are in the `foxtrail-settings` secret as well as in `.env`. A rebuilt VM writes the same values back, so it can read the connections Foxtrail and DevLake stored.

## Change size later

Set `size` (or `machine_type`, `data_disk_size_gb`) in `terraform.tfvars` and run `terraform apply`. A new machine type stops and starts the VM, a few minutes of downtime. The data disk grows in place and the startup script grows its file system at the next boot (`sudo resize2fs /dev/disk/by-id/google-foxtrail-data` does it at once); a disk never shrinks.

Changing size from small to medium also changes the default `database` from on the VM to Cloud SQL. Terraform then creates Cloud SQL, and the VM's next boot points Foxtrail at it, empty: the data in the VM's PostgreSQL is not copied. To keep your data, set `database = "on_vm"` in `terraform.tfvars` before you change `size`, or move the data yourself with `pg_dump` and `pg_restore` ([Database setup](../../docs/database.md)).

## Upgrade

On the VM, check out the newer release tag and run the installer again, as in [generic/docker-vm](../../generic/docker-vm/README.md#day-to-day):

```sh
cd /opt/foxtrail && sudo git fetch --tags && sudo git checkout v<new>
sudo systemctl restart foxtrail-bootstrap
```

`foxtrail-bootstrap` runs `install.sh` with the same settings. Set `templates_ref` to the same tag in `terraform.tfvars`, so that a rebuilt VM starts on it. More: [Upgrades, health checks and backups](../../docs/operations.md).

## Delete

The VM and the Cloud SQL instance have deletion protection on. To delete everything Terraform made, set `deletion_protection = false` in `terraform.tfvars`, run `terraform apply`, then `terraform destroy`. What remains:

- The data disk's last snapshot (Terraform takes one before deleting it) and the scheduled snapshots, which are kept after their disk is deleted. Delete them in the console under Compute Engine, Snapshots, or with `gcloud compute snapshots delete`.
- Cloud SQL's final backup, kept 30 days: [Manage backups of a deleted instance](https://cloud.google.com/sql/docs/postgres/backup-recovery/manage-backups-deleted-instance).
- The APIs Terraform turned on.

The three secrets are deleted with their values. With Cloud SQL, `terraform destroy` can stop at the private services access connection while Google still releases Cloud SQL's side of it; run it again later.

More: [Troubleshooting](../../docs/troubleshooting.md).
