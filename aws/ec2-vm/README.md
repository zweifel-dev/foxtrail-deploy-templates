# Foxtrail on one EC2 VM

One Ubuntu 24.04 VM on Amazon EC2 running Foxtrail with Docker Compose ([generic/docker-vm](../../generic/docker-vm/README.md)), made and started by Terraform. It's the simplest and cheapest AWS path, for the small and medium [sizes](../../SIZES.md). For 250 seats and more, or to run on a cluster you have, use [aws/eks](../eks/README.md).

Terraform creates the VM with a separate data disk for every Docker volume, daily snapshots, an Elastic IP, a firewall open only on 80 and 443, Session Manager access instead of SSH, two empty secrets in AWS Secrets Manager for you to fill, and with `database = "managed"` PostgreSQL 16 on Amazon RDS. At first boot the VM installs Docker, waits for your two secrets, and runs `install.sh`, which puts Caddy in front with a Let's Encrypt certificate.

| You need | |
| --- | --- |
| An AWS account | and the AWS CLI signed in to it, with the [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) |
| Terraform 1.9 or later | on your machine |
| A DNS name | you can point at the VM's address. With the default Let's Encrypt certificate, ports 80 and 443 stay open to the internet |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## What it creates per size

| | small | medium |
| --- | --- | --- |
| EC2 instance | m7i.xlarge (4 vCPU, 16 GiB) | m7i.2xlarge (8 vCPU, 32 GiB) |
| System disk (gp3, encrypted) | 30 GB | 30 GB |
| Data disk at `/var/lib/docker` (gp3, encrypted) | 150 GB | 350 GB |
| Database (default) | PostgreSQL 16 on the VM, dumped nightly | RDS db.m7g.large (2 vCPU, 8 GiB), 100 GB, standby in a second zone |
| Database with `database = "managed"` | RDS db.t4g.medium (2 vCPU, 4 GiB), 50 GB, one zone | (the default) |
| Snapshots | both disks daily, 7 kept | same |
| Elastic IP, Secrets Manager secrets | one; two (three with RDS) | same |
| Approximate cost per month, database on the VM | $166 | $329 |
| Approximate cost per month, RDS | $220 | $599 |

`database = "on_vm"` with medium, or `"managed"` with small, overrides the default. Every number above can be overridden on its own (`instance_type`, `data_volume_gb`, `database_instance_class`, ...; see [variables.tf](variables.tf)).

The costs are approximate us-east-1 on-demand list prices, December 2026, from the AWS price list files behind [EC2 On-Demand pricing](https://aws.amazon.com/ec2/pricing/on-demand/), [Amazon EBS pricing](https://aws.amazon.com/ebs/pricing/), [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/) (public IPv4 addresses), [AWS Secrets Manager pricing](https://aws.amazon.com/secrets-manager/pricing/) and [Amazon RDS for PostgreSQL pricing](https://aws.amazon.com/rds/postgresql/pricing/): 730 hours of the instance ($0.2016 and $0.4032 an hour), gp3 at $0.08 per GB-month, the address at $0.005 an hour, $0.40 per secret, and for RDS the instance hours ($0.065 for db.t4g.medium in one zone, $0.337 for db.m7g.large with a standby) and gp3 storage ($0.115 per GB-month, $0.23 with a standby). Not included: snapshots ($0.05 per GB-month of data they hold; the first holds the disks' used space, each later one only what changed) and data sent out to the internet. db.t4g instances run in unlimited mode, so a small RDS database that stays busy pays for extra CPU credits. For your own Region and numbers, use the [AWS Pricing Calculator](https://calculator.aws/).

## 1. Fill in `terraform.tfvars`

```sh
cp terraform.tfvars.example terraform.tfvars
```

Set `region`, `size`, `name`, `public_url`, `github_app_id` and `initial_admin_email`. By default Terraform makes a small VPC: one public subnet for the VM, two private subnets for RDS with a managed database, and no NAT gateway. To use your own, set `create_network = false` and give `vpc_id`, `subnet_id` (a public subnet) and, for RDS, `database_subnet_ids`.

With a managed database, the administrator's password is generated and kept in the Terraform state as well as in Secrets Manager. Keep the state in a protected remote backend, such as an S3 bucket with encryption and versioning.

## 2. Apply

```sh
terraform init
terraform apply
```

It takes a few minutes, or about 15 with RDS: the VM is made once the database is ready.

## 3. Put the two secrets

Put your license key in `license.key` and the GitHub App's private key in `github-app.pem`, then run the commands Terraform prints:

```sh
terraform output -raw put_secrets
```

They look like this:

```sh
aws secretsmanager put-secret-value --region us-east-1 \
  --secret-id arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/license-key-AbCdEf \
  --secret-string file://license.key
aws secretsmanager put-secret-value --region us-east-1 \
  --secret-id arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/github-app-private-key-AbCdEf \
  --secret-string file://github-app.pem
```

Terraform never sees these two values. The VM checks every minute, and starts the install once both are there. Only the VM can read them: its role may read these secrets and nothing else.

## 4. Point DNS at the VM

```sh
terraform output dns_record
```

Add that A record. Caddy asks Let's Encrypt for the certificate once the name resolves to the VM, and retries until it does.

## 5. Sign in

Follow the install and read the first administrator's one-time password in a Session Manager shell:

```sh
aws ssm start-session --region us-east-1 --target "$(terraform output -raw instance_id)"
sudo journalctl -fu foxtrail-bootstrap
sudo grep FOXTRAIL_INITIAL_ADMIN_PASSWORD /opt/foxtrail/compose/.env
```

The first start migrates the database, which can take up to 15 minutes after the secrets arrive. Open your address and sign in as the administrator. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations) and [give people access](https://foxtrail.tech/docs/administration/users-and-roles).

`terraform output next_steps` prints steps 3 to 5 with your values.

## Day to day

Open a shell with `aws ssm start-session --target <instance id>`; there is no SSH. Then use `sudo foxtrail-compose ps`, `logs app` and `restart` as [generic/docker-vm](../../generic/docker-vm/README.md#day-to-day) shows.

At every boot, `foxtrail-bootstrap.service` fetches the two secrets again and runs `install.sh`, which keeps the settings it generated. To take a new license key, put it in Secrets Manager and run `sudo systemctl restart foxtrail-bootstrap`.

## Backups

- **Snapshots.** Both disks are snapshotted every day at `snapshot_time` (04:30 UTC), seven kept. The data disk holds every Docker volume, the local database included; the system disk holds `/opt/foxtrail/compose/.env` (the session secret and DevLake's encryption secret) and the nightly dumps in `/var/backups/foxtrail`.
- **The local database** is also dumped every night at 03:30, seven days kept. Copy the dumps off the VM if you want them outside this account.
- **RDS** keeps seven days of automated backups, for a restore to any point in that time.

To restore the data disk: in the EC2 console, make a volume from a snapshot in the VM's zone, with the tag `FoxtrailSnapshot` set to your `name`. Stop the VM, detach the data disk, attach the new volume as `/dev/sdf` and start the VM; it mounts the volume by its file system's id. Then tell Terraform about the new volume:

```sh
terraform state rm aws_volume_attachment.data aws_ebs_volume.data
terraform import aws_ebs_volume.data <new volume id>
terraform import aws_volume_attachment.data /dev/sdf:<new volume id>:<instance id>
```

## Change the size later

Change `size` in `terraform.tfvars` and run `terraform apply`. The VM stops and starts with the new instance type (a few minutes of downtime) and the data disk grows in place; the next boot grows its file system. Disks only grow.

The database stays where it is: the VM's settings come from its first boot. small and medium have different database defaults, so set `database` to what you run now (`"on_vm"` or `"managed"`) before you change size. Moving the database from the VM to RDS is a dump and restore with `pg_dump` and `pg_restore`, not a setting.

## Upgrade

In a Session Manager shell:

```sh
cd /opt/foxtrail
sudo git fetch --tags && sudo git checkout v<new>
sudo systemctl restart foxtrail-bootstrap
```

Read [CHANGELOG.md](../../CHANGELOG.md) first. Ubuntu installs its security updates by itself (unattended-upgrades). A newer Ubuntu image in Canonical's parameter does not replace the VM, and nor do changes to the first-boot settings (`public_url`, `github_app_id`, `templates_ref`): to change those later, run `install.sh` with the new option, as [generic/docker-vm](../../generic/docker-vm/README.md) shows.

## Delete

The VM has termination protection and RDS has deletion protection. Set `deletion_protection = false`, run `terraform apply`, then `terraform destroy`. RDS takes a final snapshot named `<name>-final` first. Snapshots of the disks are not deleted with the snapshot policy: delete them in the EC2 console when you no longer need them. The two secrets can be restored for 30 days after deletion, and their names can't be used again until then.

More: [Upgrades, health checks and backups](../../docs/operations.md), [Troubleshooting](../../docs/troubleshooting.md).
