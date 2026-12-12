# Terraform module: Amazon ECS on Fargate

Runs Foxtrail on ECS on Fargate. It is an example of [running the containers](../../docs/containers.md) on a container platform. It creates the ECS cluster (or uses yours), an Application Load Balancer, security groups, an EFS file system for `/data`, Cloud Map names and log groups.

Uses Terraform 1.9 or later and the AWS provider 6. Every input is described in `variables.tf`.

## What you need

- A VPC with private subnets in at least two Availability Zones and outbound HTTPS (a NAT gateway or VPC endpoints). DNS resolution and DNS host names must be on: Cloud Map needs them.
- PostgreSQL 16, such as RDS for PostgreSQL with automated backups on: [Database setup](../../docs/database.md).
- A certificate in AWS Certificate Manager for Foxtrail's host name.
- A GitHub App and a license key: [Prerequisites](../../docs/prerequisites.md).

## Install

1. Create the database and roles: [Database setup](../../docs/database.md).
2. Store Foxtrail's secret settings in AWS Secrets Manager as one JSON secret whose keys are the variable names. With `jq`, which keeps the line breaks of the App's key:

   ```sh
   jq -n \
     --arg db 'postgresql://foxtrail:<password>@<host>:5432/foxtrail?sslmode=require' \
     --arg session "$(openssl rand -base64 48)" \
     --arg license "$(cat license.key)" \
     --rawfile app github-app.pem \
     --arg admin '<one-time password>' \
     '{FOXTRAIL_DATABASE_URL: $db, FOXTRAIL_SESSION_SECRET: $session, FOXTRAIL_LICENSE_KEY: $license,
       FOXTRAIL_GITHUB_APP_PRIVATE_KEY: $app, FOXTRAIL_INITIAL_ADMIN_PASSWORD: $admin}' > foxtrail-secret.json
   aws secretsmanager create-secret --name acme/foxtrail --secret-string file://foxtrail-secret.json
   rm foxtrail-secret.json
   ```

   Do the same for DevLake (`acme/foxtrail-devlake` with keys `DB_URL` and `ENCRYPTION_SECRET`; values in [Configuration reference](../../docs/configuration.md#devlake)) and, with the Collector, `acme/foxtrail-collector` (`FOXTRAIL_OTEL_TOKEN`, plus `DD_API_KEY` or `NEW_RELIC_LICENSE_KEY`).
3. Copy `terraform/examples/ecs/` to your own Terraform folder, change its module `source` to `git::https://github.com/zweifel-dev/foxtrail-deploy-templates.git//terraform/ecs?ref=v0.1.0`, copy `terraform.tfvars.example` to `terraform.tfvars` and fill it in.
4. Apply:

   ```sh
   terraform init
   terraform plan
   terraform apply
   ```

5. Point a DNS record for your host name at the `alb_dns_name` output (a Route 53 alias record uses `alb_zone_id` too).
6. Open your address and sign in as the initial administrator.

`secret_env_names` lists the keys your secret holds. ECS refuses to start a task whose secret lacks a key it names, so when you add an optional key (such as `FOXTRAIL_GITHUB_WEBHOOK_SECRET`) to the secret, add it to the list as well.

## Settings

The module passes the settings in the [Configuration reference](../../docs/configuration.md). Their variables:

| Setting | Variable |
| --- | --- |
| `FOXTRAIL_PUBLIC_URL` | `public_url` |
| Secret settings | the JSON secret `secret_arn`, keys listed in `secret_env_names` |
| `FOXTRAIL_GITHUB_APP_ID` | `github_app_id` |
| `FOXTRAIL_INITIAL_ADMIN_EMAIL` | `initial_admin_email` |
| `FOXTRAIL_AUTH_MODE` | `auth_mode` |
| `FOXTRAIL_OIDC_ISSUER`, `FOXTRAIL_OIDC_CLIENT_ID` | `oidc_issuer`, `oidc_client_id` |
| `FOXTRAIL_MODEL_BASE_URL`, `FOXTRAIL_MODEL_ID` | `model_base_url`, `model_id` |
| `FOXTRAIL_ALTERNATE_HOST` | `alternate_host` |
| `FOXTRAIL_DEVLAKE_URL` | set for you: `http://devlake.<namespace>:8080` |
| `FOXTRAIL_DEVLAKE_SCHEMA` | `devlake_schema` |
| `FOXTRAIL_DELIVERY_COLLECT_CRON`, `FOXTRAIL_DELIVERY_SYNC_MINUTES` | `delivery_collect_cron`, `delivery_sync_minutes` |
| `FOXTRAIL_USAGE_RETENTION_DAYS`, `FOXTRAIL_PRODUCTS_ENABLED`, `FOXTRAIL_AI_ATTRIBUTION_ENABLED` | `usage_retention_days`, `products_enabled`, `ai_attribution_enabled` |
| Any other plain setting, such as `HTTPS_PROXY` | `environment` |
| DevLake's `DB_URL`, `ENCRYPTION_SECRET` | the JSON secret `devlake_secret_arn` |
| Collector on, and which file | `collector_enabled`, `collector_config` |
| Collector secret settings | the JSON secret `collector_secret_arn` |
| `DD_SITE`, `NEW_RELIC_OTLP_ENDPOINT` | `collector_environment` |

A private registry: set `repository_credentials_arn`.

## Network

- The load balancer is internal by default (`alb_internal = true`). GitHub then cannot deliver webhooks and repositories refresh on the schedule. Set `alb_internal = false` and limit `alb_ingress_cidrs` to receive them.
- `database_security_group_id` adds rules that admit 5432 from Foxtrail and DevLake to your database's security group.
- Agents send OTLP to the `collector_otlp_http_endpoint` output (`http://collector.<namespace>:4318`; gRPC on 4317). `collector_ingress_cidrs` and `collector_ingress_security_group_ids` say who may send.

## Sizing

| Part | Default |
| --- | --- |
| `foxtrail` and `zoekt` task | 2 vCPU and 8 GiB (`foxtrail_cpu`, `foxtrail_memory`); 1 GiB of it reserved for zoekt (`zoekt_memory_reservation`) |
| `devlake` | 0.5 vCPU and 2 GiB (`devlake_cpu`, `devlake_memory`) |
| `collector` | 0.25 vCPU and 512 MiB (`collector_cpu`, `collector_memory`) |
| `/data` | EFS, which grows as needed |

## Operations

- **Upgrade:** change the module's `ref` to the newer tag (or set `image_tag`), then `terraform apply`. Take a database snapshot first: [Upgrades](../../docs/operations.md#upgrade).
- **One copy:** the service runs one task with a minimum healthy of 0 and a maximum of 100 percent, so each upgrade has a short outage.
- **Failed deployment:** the circuit breaker stops a failing deployment without rolling it back, because an older image must not start on a database a newer one migrated. The previous task keeps running.
- **Health checks:** ECS ignores failing checks for 900 seconds after a task starts (`health_check_grace_seconds`). The container check asks `/livez` (`liveness_path`; set `"/healthz"` for an image older than `/livez`). A task the load balancer marks unhealthy for long enough is replaced, so a long database outage does restart the Foxtrail task.
- **Storage:** `/data` is on EFS, the only persistent storage a Fargate task can mount that survives the task being replaced, possibly in another Availability Zone. Both containers mount the same access point as uid 1000. EFS is slower for `git` and indexing than a local disk; if the first full sync of a large estate is too slow, tell us at support@foxtrail.tech.
- **Logs:** Foxtrail and zoekt log to `/ecs/<name>/foxtrail` (zoekt under the stream prefix `zoekt`), DevLake to `/ecs/<name>/devlake`, the Collector to `/ecs/<name>/collector`.

## Troubleshooting

- **`ResourceInitializationError` with a secrets message:** the secret lacks a key that `secret_env_names` names.
- **Delivery tools cannot reach DevLake:** check that the VPC has DNS resolution and DNS host names on.
- Everything else: [Troubleshooting](../../docs/troubleshooting.md).
