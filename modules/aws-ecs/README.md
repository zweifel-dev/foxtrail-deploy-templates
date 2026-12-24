# Terraform module: Foxtrail on Amazon ECS

The ECS part of the AWS templates: the ECS cluster (or yours), the services for Foxtrail and its delivery collector on Fargate or on EC2 instances, an Application Load Balancer, security groups, EFS for `/data`, Cloud Map names, log groups and, optionally, the OpenTelemetry Collector. It runs [the containers](../../docs/containers.md) as that page describes.

Most people want a template instead: [aws/ecs-fargate](../../aws/ecs-fargate/) or [aws/ecs-ec2](../../aws/ecs-ec2/) call this module and also create the network, the database, the certificate and the secrets, with the install steps in their READMEs. Call the module yourself when you have those already.

Uses Terraform 1.9 or later and the AWS provider 6. Every input is described in `variables.tf`.

## What it expects

- A VPC with DNS resolution and DNS host names on (Cloud Map needs them), private subnets in at least two Availability Zones with outbound HTTPS, and subnets for the load balancer.
- PostgreSQL 16, its database and roles ([Database setup](../../docs/database.md)), or `database_init = true` and the administrator's URL in the secret.
- An issued ACM certificate for the public host name.
- Secrets Manager secrets (JSON, one key per setting) holding Foxtrail's and its delivery collector's secret settings.

## Inputs

| Input | Default | What it does |
| --- | --- | --- |
| `name`, `tags` | `foxtrail`, `{}` | Name prefix and tags for every resource |
| `size` | `small` | `small`, `medium` or `large` ([SIZES.md](../../SIZES.md)): the task sizes and, with `capacity = "ec2"`, the instance type |
| `capacity` | `fargate` | `fargate`, or `ec2`: an Auto Scaling group of ECS-optimized Amazon Linux 2023 x86_64 instances behind an ECS capacity provider with managed scaling. With `ec2`, the module creates the cluster (`cluster_arn` must be null) |
| `foxtrail_cpu`, `foxtrail_memory`, `devlake_cpu`, `devlake_memory` | from `size` | Override one task size (CPU units, MiB): Foxtrail's, or the delivery collector's |
| `instance_type`, `ami_id`, `max_instances`, `root_volume_size` | from `size`, newest ECS AMI, `2`, `50` | With `capacity = "ec2"` |
| `vpc_id`, `private_subnet_ids`, `alb_subnet_ids` | | Where it runs |
| `alb_internal`, `alb_ingress_cidrs` | `true`, the VPC's range | Who reaches the load balancer |
| `certificate_arn` | | The certificate the HTTPS listener serves |
| `public_url`, `github_app_id`, `initial_admin_email` | | Foxtrail's address, GitHub App id and first administrator |
| `secret_arn`, `secret_env_names` | | The secret with Foxtrail's secret settings and the keys it holds |
| `provided_secret_arn`, `provided_secret_env_names` | null, the license key and GitHub App key | A second secret for the values you bring; its keys are read from there instead |
| `devlake_secret_arn` | | The secret with the delivery collector's `DB_URL` and `ENCRYPTION_SECRET` (it may be the same secret) |
| `database_init`, `database_init_image` | `false`, `postgres:16.16` | Run [database/create.sql](../../database/create.sql) in a `database-init` container before Foxtrail starts, with `DATABASE_ADMIN_URL`, `FOXTRAIL_DB_PASSWORD` and `DEVLAKE_DB_PASSWORD` from `secret_arn` |
| `database_security_group_id` | null | Your database's security group: the module admits 5432 from both tasks. It must be known at plan time (an existing group); for a group created in the same apply, add the rules yourself from the `security_group_ids` output, as the templates do |
| `image_repository`, `image_tag`, `repository_credentials_arn` | `ghcr.io/zweifel-dev/foxtrail`, `1.1.1`, null | The image |
| `auth_mode`, `oidc_issuer`, `oidc_client_id` | `password` | Sign-in |
| `model_base_url`, `model_id`, `alternate_host`, `delivery_collect_cron`, `usage_retention_days`, `products_enabled`, `ai_attribution_enabled`, `environment` | Foxtrail's defaults | [Optional settings](../../docs/configuration.md#optional); `environment` takes any other plain setting |
| `collector_enabled`, `collector_config`, `collector_secret_arn`, `collector_environment`, `collector_ingress_cidrs`, `collector_ingress_security_group_ids` | off | The OpenTelemetry Collector |
| `cluster_arn`, `service_discovery_namespace`, `log_retention_days` | new cluster, `<name>.internal`, `30` | Platform |
| `health_check_grace_seconds`, `liveness_path`, `zoekt_memory_reservation` | `900`, `/livez`, `1024` | Health checks, and the memory (MiB) reserved for code search |

ECS refuses to start a task whose secret lacks a key it names (`ResourceInitializationError`), so list exactly the keys each secret holds.

## Outputs

`alb_dns_name`, `alb_zone_id`, `cluster_arn`, `cluster_name`, `service_names`, `security_group_ids`, `efs_file_system_id`, `log_groups`, `task_sizes`, `instance_type` and `autoscaling_group_name` (with `ec2`), `collector_otlp_http_endpoint`.

## Behavior

- **One copy**: each service runs one task with a minimum healthy of 0 and a maximum of 100 percent, so each change has a short outage.
- **Failed deployment**: the circuit breaker stops a failing deployment after three failed starts without rolling it back, because an older image must not start on a database a newer one migrated. Start a new one with `aws ecs update-service --force-new-deployment`.
- **Health checks**: ECS ignores failing checks for `health_check_grace_seconds` after a task starts. The container check asks `liveness_path`; the load balancer asks `/healthz`.
- **Storage**: `/data` is on EFS with either capacity, mounted by both containers through an access point as uid 1000, with TLS and IAM authorization.
- **EC2 capacity**: the tasks keep the awsvpc network mode. The instances require IMDSv2 and block the tasks from the instance metadata. A new AMI or instance type replaces the instance through an instance refresh that starts the new one first.
- **Logs**: `/ecs/<name>/foxtrail` (streams `foxtrail`, `zoekt` for code search, and `database-init`), `/ecs/<name>/devlake` (the delivery collector), `/ecs/<name>/collector`.

