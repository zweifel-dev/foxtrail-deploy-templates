# Foxtrail on Amazon EKS

The Helm chart on an EKS cluster you already run, behind an Application Load Balancer. Terraform in this folder makes what the chart needs beside the cluster: PostgreSQL 16 on RDS and an ACM certificate. Pick it when your team already runs EKS; without a cluster, the ECS or single-VM templates are simpler.

| You need | |
| --- | --- |
| An EKS cluster, 1.34 or later | amd64 nodes with room for your [size](../../SIZES.md) |
| The [AWS Load Balancer Controller](https://docs.aws.amazon.com/eks/latest/userguide/aws-load-balancer-controller.html) | for the Ingress |
| The [Amazon EBS CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) and a gp3 StorageClass | for `/data`. New clusters have none: `kubectl apply -f storageclass-gp3.yaml` |
| Outbound HTTPS from the nodes | a NAT gateway, to GitHub and the license server |
| Terraform 1.9 or later, Helm 3 or 4, kubectl, openssl, the AWS CLI | on your machine, signed in to the account |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |

## What it creates per size

| | small | medium | large |
| --- | --- | --- | --- |
| RDS for PostgreSQL 16 | db.t4g.medium (2 vCPU, 4 GiB), one zone | db.m7g.large (2 vCPU, 8 GiB), standby in a second zone | db.m7g.xlarge (4 vCPU, 16 GiB), standby in a second zone |
| Database storage (gp3, encrypted) | 50 GB | 100 GB | 200 GB |
| ACM certificate | one, for your host (free) | same | same |
| Approximate cost per month | $53 | $269 | $538 |

Every size also gets a security group that admits only the cluster on 5432, a parameter group that requires TLS (`rds.force_ssl=1`), seven days of automated backups and deletion protection. The chart's requests for each size are in [SIZES.md](../../SIZES.md).

The costs are approximate us-east-1 on-demand list prices, December 2026, from the [AWS price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.json) behind [Amazon RDS for PostgreSQL pricing](https://aws.amazon.com/rds/postgresql/pricing/): the instance hours (730 a month) and gp3 storage ($0.115 per GB-month in one zone, $0.23 with a standby). Backups up to the database's size are included. db.t4g instances run in unlimited mode, so a small database that stays busy pays for extra CPU credits. Not included: the cluster and its nodes, and the load balancer the controller creates (about $16 a month plus capacity units, [Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)). For your own Region and numbers, use the [AWS Pricing Calculator](https://calculator.aws/).

## 1. Fill in `terraform.tfvars`

```sh
cp terraform.tfvars.example terraform.tfvars
```

Set `region`, `size`, `name`, `cluster_name` and `public_url`. Terraform reads the VPC, subnets and cluster security group from the cluster. To choose them yourself, give `vpc_id`, `database_subnet_ids` and `database_client_security_group_ids` instead of `cluster_name`. Self-managed nodes don't carry the cluster security group: add theirs to `database_client_security_group_ids`. Every other variable has a default; [variables.tf](variables.tf) describes each one.

The database administrator's password is generated and kept in the Terraform state. Keep the state in a protected remote backend, such as an S3 bucket with encryption and versioning.

## 2. Apply

```sh
terraform init
terraform apply
```

The database takes about 10 minutes, longer with a standby. Without `route53_zone_id` or `certificate_arn`, add the record from `terraform output certificate_validation_record` to your DNS: ACM issues the certificate within minutes of seeing it. With `route53_zone_id`, Terraform adds the record and waits for the certificate itself.

`terraform output next_steps` prints steps 3 to 5 with your values filled in.

## 3. Create the Secrets

Put your license key in `license.key` and the GitHub App's private key in `github-app.pem` in this folder, point kubectl at the cluster, and run [setup.sh](../../generic/kubernetes/README.md):

```sh
aws eks update-kubeconfig --region us-east-1 --name acme-prod
DATABASE_ADMIN_PASSWORD="$(terraform output -raw database_admin_password)" \
  ../../generic/kubernetes/setup.sh \
  --license-key license.key --github-app-key github-app.pem \
  --database-host "$(terraform output -raw database_host)" \
  --database-admin-user "$(terraform output -raw database_admin_user)"
```

`setup.sh` creates the Secrets `foxtrail` and `foxtrail-devlake` in namespace `foxtrail`, generates the role passwords, the session secret, DevLake's encryption secret and a one-time administrator password, and prints that password. The two secrets you bring go straight from your files into the cluster, so this template keeps no copy of them in AWS Secrets Manager. To keep every value in Secrets Manager instead, see [secrets.md](secrets.md).

## 4. Install

In [values.yaml](values.yaml), set `size` (the same as in `terraform.tfvars`), `publicUrl`, `github.appId`, `initialAdmin.email` and `ingress.certificateArn` (`terraform output -raw certificate_arn`). Then:

```sh
helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml
```

With `databaseInit.enabled: true` (already set), Foxtrail creates its database and roles on RDS before it starts. The first start migrates the database, which can take up to 15 minutes.

## 5. Point DNS at the load balancer and sign in

```sh
kubectl get ingress -n foxtrail foxtrail
```

Add a DNS record for your host (a CNAME, or a Route 53 alias) at the address shown. Then:

```sh
kubectl rollout status -n foxtrail deploy/foxtrail --timeout=15m
```

Open your address and sign in as the initial administrator with the password `setup.sh` printed. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations) and [give people access](https://docs.foxtrail.tech/administration/users-and-roles).

## Only the values file, with your own database

Skip Terraform if you already have PostgreSQL 16 and a certificate in ACM. Either give `setup.sh` your server's administrator as in step 3, or create the database and roles yourself ([Database setup](../../docs/database.md)), create the Secrets as [secrets.md](secrets.md) shows, and set `databaseInit.enabled: false`. Then set `ingress.certificateArn` and install as in step 4.

| File | Use |
| --- | --- |
| `values.yaml` | The template's path: size, the ALB preset, database set-up at start. |
| `values-microsoft-sign-in.yaml` | Microsoft sign-in, Secrets made by hand. |
| `values-collector.yaml` | With the OpenTelemetry Collector, Secrets made by hand. |
| `storageclass-gp3.yaml` | A gp3 StorageClass, for clusters that have none. |
| [secrets.md](secrets.md) | The Secrets by hand, including how to keep them in AWS Secrets Manager. |

## Load balancer settings

`ingress.preset: aws-alb` (or the older `ingress.className: alb`) adds the AWS Load Balancer Controller's annotations: IP targets, HTTP 80 redirected to HTTPS 443, TLS 1.3 and 1.2, health check `GET /healthz`. Two more values apply:

| Value | Notes |
| --- | --- |
| `ingress.scheme` | `internal` (default) or `internet-facing`. With `internal`, GitHub cannot deliver webhooks and repositories refresh on the schedule. |
| `ingress.certificateArn` | The ACM certificate for `publicUrl`'s host. Required. |

`ingress.annotations` is merged over the preset's.

## EKS notes

- **NetworkPolicy.** EKS enforces NetworkPolicies only when the VPC CNI's network policy agent is on. Turn it on before you set `networkPolicy.enabled: true`.
- **Service account.** Foxtrail needs no AWS permissions. `serviceAccount.annotations` is there if your cluster requires an IAM role annotation anyway.
- **Database access.** If `/healthz` answers 503 with `"check": "database"`, the database's security group doesn't admit your nodes or pods: add their group to `database_client_security_group_ids` and apply again.

## Change the size later

Change `size` in `terraform.tfvars` and in `values.yaml`, then:

```sh
terraform apply
helm upgrade foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml
```

RDS applies a new instance class in the next maintenance window; add `database_apply_immediately = true` to apply it now. Either way the database restarts, or with a standby fails over in a minute or two. Storage only grows. The larger `/data` volume needs `allowVolumeExpansion: true` on the StorageClass (`storageclass-gp3.yaml` has it).

## Upgrade

Check out the new release tag of this repository and read [CHANGELOG.md](../../CHANGELOG.md). Then `terraform apply` and the `helm upgrade` above. RDS applies PostgreSQL 16 minor versions in its maintenance window. More: [Upgrades, health checks and backups](../../docs/operations.md).

## Delete

```sh
helm uninstall foxtrail -n foxtrail
```

The `/data` volume stays if the StorageClass has `reclaimPolicy: Retain`. The database has deletion protection: set `deletion_protection = false`, run `terraform apply`, then `terraform destroy`. RDS takes a final snapshot named `<name>-final` first and keeps it until you delete it. Automated backups go with the database.

More: [Install on Kubernetes](../../docs/kubernetes.md) (every option), [Troubleshooting](../../docs/troubleshooting.md).
