# Foxtrail on Amazon ECS with Fargate

Terraform that runs Foxtrail on Amazon ECS on Fargate, with RDS for PostgreSQL, in your AWS account. Pick it on AWS when you don't run a Kubernetes cluster and don't want to look after servers: there is no machine to patch, and every size from `small` to `large` fits. Pick [aws/ecs-ec2](../ecs-ec2/) instead if you must run on EC2 instances (Savings Plans or Reserved Instances you already pay for, or a policy against Fargate).

You set six values. Terraform generates every password and secret; you bring the license key and the GitHub App's private key, which go straight into AWS Secrets Manager.

| You need | |
| --- | --- |
| An AWS account | and credentials allowed to create VPC, ECS, RDS, EFS, IAM, ACM and Secrets Manager resources |
| Terraform 1.9 or later, the AWS CLI and `jq` | on the machine you run Terraform from |
| A host name | such as `foxtrail.acme.example.com`, in a domain you can add DNS records to (Route 53 or elsewhere) |
| A GitHub App and a license key | the App's id and its private key in `github-app.pem`, the key in `license.key`: [Prerequisites](../../docs/prerequisites.md), [Getting a license key](../../docs/license-key.md) |

## What it creates

- A VPC across two Availability Zones with public and private subnets and one NAT gateway (`create_network = false` uses your VPC instead).
- An ECS cluster with two services on Fargate: Foxtrail with its code search beside it, and DevLake, which only Foxtrail can reach. Each runs one task.
- An internet-facing Application Load Balancer with HTTPS (TLS 1.2 and 1.3) and a redirect from HTTP. `alb_internal = true` keeps it inside your network; `allowed_cidrs` limits who reaches it.
- An ACM certificate for your host, validated through DNS (or yours, with `certificate_arn`).
- EFS for `/data`, encrypted, reachable only from the Foxtrail task.
- RDS for PostgreSQL 16: private, encrypted, TLS required, seven days of automated backups, deletion protection on, reachable only from the two tasks. At each start, a `database-init` container creates the database, its two roles and DevLake's schema ([database/create.sql](../../database/create.sql)).
- Two Secrets Manager secrets: `foxtrail/generated` with the values Terraform generates, and `foxtrail/provided`, empty, for your license key and GitHub App key.
- CloudWatch log groups, kept 30 days.

### Per size

| Size | Foxtrail and search (Fargate) | DevLake (Fargate) | PostgreSQL (RDS, gp3) | `/data` | About per month |
| --- | --- | --- | --- | --- | --- |
| `small` | 2 vCPU, 8 GiB | 0.5 vCPU, 2 GiB | db.t4g.medium, 50 GiB, one zone | EFS, grows as needed | $256 |
| `medium` | 4 vCPU, 16 GiB | 1 vCPU, 4 GiB | db.m7g.large, 100 GiB, standby in a second zone | EFS | $624 |
| `large` | 8 vCPU, 32 GiB | 2 vCPU, 8 GiB | db.m7g.xlarge, 200 GiB, standby in a second zone | EFS | $1,180 |

Approximate us-east-1 on-demand list prices, December 2026, for 730 hours a month, read from the [AWS Price List API](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/index.json) offer files for Fargate, RDS, EC2, Elastic Load Balancing, EFS, VPC and Secrets Manager (also shown on [Fargate pricing](https://aws.amazon.com/fargate/pricing/), [RDS for PostgreSQL pricing](https://aws.amazon.com/rds/postgresql/pricing/) and [EC2 on-demand pricing](https://aws.amazon.com/ec2/pricing/on-demand/)). What goes into them:

| Part | small | medium | large |
| --- | --- | --- | --- |
| Fargate ($0.04048 per vCPU-hour, $0.004445 per GB-hour) | $106 | $213 | $425 |
| RDS instance and storage (db.t4g.medium $0.065 an hour; db.m7g.large Multi-AZ $0.337; db.m7g.xlarge Multi-AZ $0.674; gp3 $0.115 per GB-month, $0.23 Multi-AZ) | $53 | $269 | $538 |
| EFS Standard at $0.30 per GB-month, if `/data` holds the [size's](../../SIZES.md) 100, 250 or 500 GiB | $30 | $75 | $150 |
| Load balancer ($0.0225 an hour and one capacity unit at $0.008) | $22 | $22 | $22 |
| NAT gateway ($0.045 an hour) and three public IPv4 addresses ($0.005 an hour each) | $44 | $44 | $44 |
| Two secrets ($0.40 each) | $1 | $1 | $1 |

Not included: data through the NAT gateway ($0.045 per GB) and out to the internet, EFS reads and writes ($0.03 and $0.06 per GB), more load balancer capacity units, backup storage beyond the database's size, and CloudWatch Logs. With `create_network = false` the NAT gateway and its address are yours already. For your own numbers, use the [AWS Pricing Calculator](https://calculator.aws/).

## 1. Fill in the values

```sh
git clone --branch v0.2.0 https://github.com/zweifel-dev/foxtrail-deploy-templates
cd foxtrail-deploy-templates/aws/ecs-fargate
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`: the Region, the size, your address, the GitHub App's id and the first administrator's email. If your domain is a Route 53 hosted zone in the same account, set `route53_zone_id` too: Terraform then adds both DNS records itself and steps 2 and 4 shrink to one command. `variables.tf` lists every other setting; each has a default, and each number the size picks has an override (`foxtrail_memory`, `database_storage_gb` and so on).

The Terraform state holds the generated passwords. Keep it in a protected remote backend, such as an S3 bucket with encryption, versioning and access limited to the people who run Terraform. Add a `backend.tf` before the first `terraform init`:

```hcl
terraform {
  backend "s3" {
    bucket       = "acme-terraform-state"
    key          = "foxtrail/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

## 2. Create it

With `route53_zone_id` or `certificate_arn` set:

```sh
terraform init
terraform apply
```

Without them, create the certificate first, add its validation record, then the rest:

```sh
terraform init
terraform apply -target=aws_acm_certificate.this
terraform output certificate_validation
```

Add the CNAME record it shows (name, value) at your DNS provider, then:

```sh
terraform apply
```

This apply waits until ACM has issued the certificate, which takes a few minutes once the record is visible. A first apply takes 15 to 30 minutes, most of it the database.

## 3. Put the license key and the GitHub App key

Save the commands Terraform prints, then run them in the folder holding `license.key` and `github-app.pem` (keep those two files out of this repository's folder):

```sh
terraform output -raw put_secrets > ~/put-foxtrail-secrets.sh
cd ~/foxtrail-keys    # the folder holding license.key and github-app.pem
bash ~/put-foxtrail-secrets.sh
```

The commands look like this, with your Region, secret and cluster filled in:

```sh
jq -n --arg license "$(cat license.key)" --rawfile app github-app.pem \
  '{FOXTRAIL_LICENSE_KEY: $license, FOXTRAIL_GITHUB_APP_PRIVATE_KEY: $app}' \
  | aws secretsmanager put-secret-value --region us-east-1 \
      --secret-id arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/provided-AbCdEf --secret-string file:///dev/stdin
aws ecs update-service --region us-east-1 --cluster foxtrail \
  --service foxtrail --force-new-deployment --query service.serviceName --output text
aws ecs wait services-stable --region us-east-1 --cluster foxtrail \
  --services foxtrail
aws ecs update-service --region us-east-1 --cluster foxtrail \
  --service foxtrail-devlake --force-new-deployment --query service.serviceName --output text
```

Why the last three: until the secret has a value, the Foxtrail task cannot start (ECS reports `ResourceInitializationError`), and DevLake fails too because its database role does not exist yet. After three failed starts, the deployment circuit breaker marks each deployment failed and ECS stops trying. The commands start Foxtrail again (its `database-init` creates the database and roles), wait until it runs, then start DevLake. The first start migrates the database, which can take up to 15 minutes; if `aws ecs wait` gives up before that, run the last command again once Foxtrail runs.

## 4. Point your host at the load balancer

Without `route53_zone_id`, add a CNAME record for your host to the load balancer:

```sh
terraform output dns_record
```

## 5. Sign in

Open your address and sign in with the `initial_admin_email` and this password:

```sh
terraform output -raw initial_admin_password
```

Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations) and [give people access](https://docs.foxtrail.tech/administration/users-and-roles).

## Change size later

Set `size` in `terraform.tfvars` and run `terraform apply`. ECS replaces both tasks with the new sizes; Foxtrail stops before its new task starts, so expect a few minutes' outage. The database class changes at once (a restart of a few minutes, or a failover when there is a standby); going from `small` to `medium` also adds the standby. To change one number only, set its override instead, such as `foxtrail_memory = 12288`.

## Upgrade

1. Take a database snapshot: `aws rds create-db-snapshot --db-instance-identifier foxtrail --db-snapshot-identifier foxtrail-before-upgrade`.
2. Check out the newer release tag of this repository (`git fetch --tags && git checkout v<new>`), read its [CHANGELOG](../../CHANGELOG.md), and run `terraform apply`. To move only the Foxtrail image, set `image_tag`.

The deployment circuit breaker stops a failing upgrade without rolling back, because an older image must not start on a database a newer one migrated. More: [Upgrades, health checks and backups](../../docs/operations.md).

## Day to day

| To | Run |
| --- | --- |
| Read Foxtrail's log | `aws logs tail /ecs/foxtrail/foxtrail --follow` (zoekt and `database-init` are streams in the same group) |
| Read DevLake's log | `aws logs tail /ecs/foxtrail/devlake --follow` |
| Restart Foxtrail | `aws ecs update-service --cluster foxtrail --service foxtrail --force-new-deployment` |
| See why a task stopped | `aws ecs describe-tasks --cluster foxtrail --tasks $(aws ecs list-tasks --cluster foxtrail --desired-status STOPPED --query 'taskArns[0]' --output text) --query 'tasks[0].stoppedReason'` |

## Backups

- **The database**: RDS keeps seven days of automated backups and can restore to any point in them.
- **`foxtrail/generated`** holds the session secret and DevLake's `ENCRYPTION_SECRET`. Without them, Foxtrail and DevLake can't read the connections they stored. They are also in the Terraform state, so a protected, versioned state is their backup.
- **`/data`** (git mirrors and the search index) is rebuilt from your repositories if lost. No backup is set up for it.

## Delete

Deletion protection is on for the database. To delete everything:

1. Set `deletion_protection = false` in `terraform.tfvars` and run `terraform apply`.
2. Run `terraform destroy`.

RDS keeps a final snapshot, `foxtrail-final`, which you delete yourself when you no longer need it. The two secrets wait seven days before they are gone; until then a new install with the same `name` can't create them (`aws secretsmanager delete-secret --force-delete-without-recovery` removes one at once). EFS and everything on it is deleted.

## Notes

- **One copy**: each service runs one task, and Foxtrail's old task stops before the new one starts, so each change has a short outage.
- **One NAT gateway**: if its Availability Zone fails, the tasks lose outbound access (GitHub, the license check-in) until it is back. Add a second NAT gateway in your own network if that matters to you.
- **`/data` on EFS** is slower for `git` and indexing than a local disk. If the first full sync of a large estate is too slow, tell us at support@foxtrail.tech.
- **Webhooks**: GitHub reaches Foxtrail only through an internet-facing load balancer that `allowed_cidrs` lets it through. Otherwise repositories refresh on the schedule.
- The ECS parts come from [modules/aws-ecs](../../modules/aws-ecs/), which you can also call from your own Terraform.

More: [Troubleshooting](../../docs/troubleshooting.md), [What runs](../../docs/architecture.md).
