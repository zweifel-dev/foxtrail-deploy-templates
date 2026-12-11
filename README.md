# Foxtrail deploy

Templates for running Foxtrail on your own AWS account: a Helm chart for Amazon EKS, a Terraform module for Amazon ECS on Fargate, a Docker Compose file for a one-machine trial, and OpenTelemetry Collector configurations for sending your coding agents' telemetry to Foxtrail and, if you want, to Datadog or New Relic.

Foxtrail gives coding assistants your organization's engineering context: it indexes your GitHub repositories, keeps a reviewed layer of knowledge about them, and serves both to Claude Code, Cursor and any other MCP client over one MCP endpoint, with a web UI for people. It also measures delivery from your GitHub, Jira, CI/CD and incident data, which Apache DevLake collects for it.

This guide is for a platform engineer who knows Kubernetes or ECS but has not seen Foxtrail before. You clone this repository, fill in your own values and apply. Every example uses the made-up company `acme`, the domain `example.com` and the AWS documentation account id `111122223333`; replace them with yours.

This repository installs one Foxtrail organization. Running several organizations on one Foxtrail (`FOXTRAIL_DIRECTORY_DATABASE_URL`, `FOXTRAIL_DATABASE_SERVERS`, `FOXTRAIL_CODE_NODES`, a DevLake and a search server per organization) is how Zweifel Tech runs its hosted service; it is not supported by these templates.

Contents:

- [What runs](#what-runs)
- [Prerequisites](#prerequisites)
- Quick start: [EKS](#quick-start-eks), [ECS](#quick-start-ecs), [Compose trial](#quick-start-compose-trial)
- [Configuration reference](#configuration-reference)
- [Agent telemetry](#agent-telemetry)
- [Database setup](#database-setup)
- [Upgrading and rolling back](#upgrading-and-rolling-back)
- [Backups](#backups)
- [Troubleshooting](#troubleshooting)
- [Getting a license key](#getting-a-license-key)
- [Versions and support](#versions-and-support)
- [License of this repository](#license-of-this-repository)

## What runs

```text
                 people, MCP clients, GitHub webhooks
                                 |
                                 v  HTTPS 443
                     +-----------------------+
                     |   load balancer       |   ALB (EKS: Ingress; ECS: the module's)
                     |   or Caddy (trial)    |   health check GET /healthz
                     +-----------+-----------+
                                 |  HTTP 8000
   +-----------------------------v------------------------------+
   |  Foxtrail pod (EKS) or task (ECS): one copy                 |
   |                                                             |
   |   foxtrail   migrates the database, then serves on 8000     |
   |      |                                                      |
   |      |  http://127.0.0.1:6070  (inside the pod only)        |
   |      v                                                      |
   |   zoekt      code search over the index                     |
   |                                                             |
   |   both run as uid 1000 and share /data (EBS or EFS)         |
   +------+------------------------------+-----------------------+
          |                              |
          | HTTP 8080 (inside only)      | PostgreSQL 5432, TLS
          v                              v
   +--------------+              +------------------------------+
   |  DevLake     |------------->|  your PostgreSQL 16 (RDS)    |
   |  one copy    |  schema      |  database foxtrail           |
   +--------------+  devlake     +------------------------------+

   optional: OpenTelemetry Collector (OTLP 4317 and 4318 from your agents)
             sends to Foxtrail's public address, and to Datadog or New Relic
```

| Container | Image | Port | Who reaches it |
| --- | --- | --- | --- |
| `foxtrail` | `ghcr.io/zweifel-dev/foxtrail` | 8000 | The load balancer; the Collector through the public address |
| `zoekt` | the same image, running `zoekt-webserver` | 6070 on 127.0.0.1 | Only `foxtrail`, inside the same pod or task |
| `devlake` | `apache/devlake:v1.0.3-beta18` | 8080 | Only `foxtrail` (a ClusterIP Service on EKS, a Cloud Map name on ECS). Never the load balancer: DevLake's API has no authentication |
| `collector` (optional) | `otel/opentelemetry-collector-contrib:0.166.0` | 4317 (gRPC), 4318 (HTTP) | Your coding agents |
| PostgreSQL | yours (RDS for PostgreSQL 16 recommended) | 5432 | `foxtrail` and `devlake` |

The Foxtrail image is `linux/amd64` only. The chart schedules it on amd64 nodes and the ECS task asks for `X86_64`.

## Prerequisites

### AWS

For EKS:

- An EKS cluster (1.34 or later) with amd64 nodes.
- The [AWS Load Balancer Controller](https://docs.aws.amazon.com/eks/latest/userguide/aws-load-balancer-controller.html), for the Ingress.
- The [Amazon EBS CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) and a gp3 StorageClass. New clusters have none: `examples/eks/storageclass-gp3.yaml` is one.
- Private subnets with outbound HTTPS (a NAT gateway), see [Outbound access](#outbound-access).

For ECS:

- A VPC with private subnets in at least two Availability Zones and outbound HTTPS (a NAT gateway). The module creates the ECS cluster (or uses yours), the load balancer, security groups, the EFS file system, Cloud Map names and log groups.

For both:

- **PostgreSQL 16.** Foxtrail and DevLake were tested on 16. RDS for PostgreSQL is recommended, with automated backups on. See [Database setup](#database-setup).
- **A TLS certificate** in AWS Certificate Manager for Foxtrail's host name, such as `foxtrail.acme.example.com`, and a DNS record you can point at the load balancer. Foxtrail refuses any public address that is not `https://`.

### GitHub App

Foxtrail reads your repositories through a GitHub App that you create in your GitHub organization (Settings > Developer settings > GitHub Apps) and install on the repositories Foxtrail should index.

- Repository permissions: **Metadata** read and **Contents** read, for code search. If DevLake collects GitHub data through the same App, also **Pull requests**, **Issues**, **Actions** and **Deployments** read.
- Webhook: URL `<your Foxtrail address>/api/webhooks/github`, a secret of your choice (it becomes `FOXTRAIL_GITHUB_WEBHOOK_SECRET`), events **Push**, **Repository**, **Installation repositories** and **Installation**. With an internal load balancer GitHub cannot reach the webhook; see [Network and TLS](#network-and-tls).
- Keep the App's id and download a private key (a `.pem` file).

### License key

Foxtrail needs a license key: see [Getting a license key](#getting-a-license-key). The key also names the address Foxtrail checks in with once a day.

### Outbound access

Allow outbound HTTPS (443) from:

| From | To | Why |
| --- | --- | --- |
| Foxtrail | `api.github.com`, `github.com` | GitHub App tokens, cloning and fetching repositories |
| Foxtrail | the check-in address inside your license key | the daily license check-in |
| Foxtrail | `api.anthropic.com` (or your `FOXTRAIL_MODEL_BASE_URL`) | only when a model key is set, for the drafting jobs |
| Foxtrail | `login.microsoftonline.com` | only with Microsoft sign-in |
| DevLake | each tool it collects: `api.github.com`, your Jira site, your Jenkins, `api.pagerduty.com` | collecting delivery data |
| Collector | Foxtrail's public address; Datadog (`*.datadoghq.com` for your site) or New Relic (`otlp.nr-data.net`) | sending agent telemetry |

Foxtrail honors the standard `HTTPS_PROXY` and `NO_PROXY` settings; add them through `env` (chart) or `environment` (ECS module). An air-gapped installation is not supported while the license needs its daily check-in.

### Network and TLS

The load balancer is **internal** by default: only your network reaches Foxtrail. GitHub then cannot deliver webhooks (`POST /api/webhooks/github`), so repositories refresh on the schedule instead (every 24 hours by default) and when someone presses "Run now" on Code > Repositories. Everything else works. To receive webhooks, make the load balancer internet-facing (`ingress.scheme: internet-facing` on EKS, `alb_internal = false` on ECS) and limit who reaches it with your own rules.

Foxtrail accepts requests only for the host name in its public address (and `FOXTRAIL_ALTERNATE_HOST`). `/healthz` is exempt, so the load balancer may probe with the target's address as `Host`.

## Quick start: EKS

Needs an AWS account and an EKS cluster. Run the commands from the root of this repository.

1. Create the database and roles: [Database setup](#database-setup).
2. If the cluster has no gp3 StorageClass, add one: `kubectl apply -f examples/eks/storageclass-gp3.yaml`.
3. Create the namespace and the Secrets `foxtrail` and `foxtrail-devlake`, as `examples/eks/secrets.md` shows.
4. Copy `examples/eks/values.yaml` to `my-values.yaml` and change `publicUrl`, `github.appId`, `initialAdmin.email` and `ingress.certificateArn`. For Microsoft sign-in start from `values-microsoft-sign-in.yaml`; for the Collector, from `values-collector.yaml`.
5. Install:

   ```sh
   helm install foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml
   ```

   The notes it prints say how to follow the first start. The first start migrates the database before Foxtrail serves; the startup probe allows 15 minutes.
6. When the load balancer exists (`kubectl get ingress -n foxtrail foxtrail`), point a DNS record for your host name at its address.
7. Open your address and sign in as the initial administrator with the one-time password, then set a new one. Add repositories on Code > Repositories.

Helm 3 and Helm 4 both work. To check your values before installing: `helm template foxtrail ./charts/foxtrail -f my-values.yaml`.

## Quick start: ECS

Needs an AWS account. Uses Terraform 1.9 or later and the AWS provider 6.

1. Create the database and roles: [Database setup](#database-setup).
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

   Do the same for DevLake (`acme/foxtrail-devlake` with keys `DB_URL` and `ENCRYPTION_SECRET`, see `examples/eks/secrets.md` for the values) and, with the Collector, `acme/foxtrail-collector` (`FOXTRAIL_OTEL_TOKEN`, plus `DD_API_KEY` or `NEW_RELIC_LICENSE_KEY`).
3. Copy `terraform/examples/ecs/` to your own Terraform folder, change its module `source` to `git::https://github.com/zweifel-dev/foxtrail-deploy-templates.git//terraform/ecs?ref=v0.1.0`, copy `terraform.tfvars.example` to `terraform.tfvars` and fill it in.
4. Apply:

   ```sh
   terraform init
   terraform plan
   terraform apply
   ```

5. Point a DNS record for your host name at the `alb_dns_name` output (a Route 53 alias record uses `alb_zone_id` too).
6. Sign in as in the EKS quick start.

`secret_env_names` lists the keys your secret holds. ECS refuses to start a task whose secret lacks a key it names, so when you add an optional key (such as `FOXTRAIL_GITHUB_WEBHOOK_SECRET`) to the secret, add it to the list as well.

## Quick start: Compose trial

A trial on one machine with Docker. It is not a production install: everything runs on that one machine, with its own database and no backups.

```sh
cd compose
cp .env.example .env              # then replace every value
# put github-app.pem and license.key in secrets/ (see secrets/README.md)
docker compose up -d --wait
```

Open http://localhost:8000. Foxtrail is published on this machine only (`127.0.0.1:8000`).

To serve other machines over HTTPS, set `FOXTRAIL_HOST` and `FOXTRAIL_PUBLIC_URL=https://<FOXTRAIL_HOST>` in `.env` and add the `https` profile: `docker compose --profile https up -d`. Caddy gets a Let's Encrypt certificate when the name resolves to this machine and ports 80 and 443 are reachable from the internet; set `FOXTRAIL_TLS=internal` to use Caddy's own certificate authority for a private name instead.

Stop and start with `docker compose stop` and `docker compose start`. `docker compose down -v` deletes everything, the database included.

## Configuration reference

The chart and the ECS module pass Foxtrail the settings below and no others, unless you add them yourself: plain values through `env` (chart) or `environment` (ECS), secret ones through `secretEnv` (chart, read from the same Secret) or `secret_env_names` (ECS). Secret settings live in the Secret (`secrets.name`, default `foxtrail`) or the Secrets Manager secret (`secret_arn`), each under a key named exactly as the variable.

| Setting | Required | Chart value | ECS variable | Notes |
| --- | --- | --- | --- | --- |
| `FOXTRAIL_PUBLIC_URL` | yes | `publicUrl` | `public_url` | The `https://` address people and MCP clients use. Also the OAuth issuer and the host Foxtrail accepts. |
| `FOXTRAIL_DATABASE_URL` | yes | Secret | secret | See [Database setup](#database-setup). |
| `FOXTRAIL_SESSION_SECRET` | yes | Secret | secret | A long random value. Signs cookies and protects stored connection values. Changing it signs everyone out and means entering every connection again. Back it up. |
| `FOXTRAIL_LICENSE_KEY` | yes | Secret | secret | Your license key. Foxtrail also reads `FOXTRAIL_LICENSE_KEY_FILE` (the Compose trial uses that); set exactly one. |
| `FOXTRAIL_GITHUB_APP_ID` | yes | `github.appId` | `github_app_id` | |
| `FOXTRAIL_GITHUB_APP_PRIVATE_KEY` | yes | Secret | secret | The App's private key. Foxtrail refuses to start without exactly one of this and `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`. |
| `FOXTRAIL_INITIAL_ADMIN_EMAIL` | first start | `initialAdmin.email` | `initial_admin_email` | Foxtrail refuses to start when no administrator exists and this is unset. Harmless to leave set. |
| `FOXTRAIL_INITIAL_ADMIN_PASSWORD` | first start, password sign-in | Secret (optional key) | secret | One-time password, changed at first sign-in. May be removed afterwards. |
| `FOXTRAIL_AUTH_MODE` | no | `auth.mode` | `auth_mode` | `password` (default) or `microsoft`. Microsoft sign-in is single sign-on, a Foxtrail Enterprise feature. |
| `FOXTRAIL_OIDC_ISSUER`, `FOXTRAIL_OIDC_CLIENT_ID` | with `microsoft` | `auth.oidc.issuer`, `auth.oidc.clientId` | `oidc_issuer`, `oidc_client_id` | Your Entra app registration. Its redirect URI is `<FOXTRAIL_PUBLIC_URL>/auth/callback`. |
| `FOXTRAIL_OIDC_CLIENT_SECRET` | with `microsoft` | Secret | secret | |
| `FOXTRAIL_GITHUB_WEBHOOK_SECRET` | no | Secret (optional key) | secret | Unset, webhook deliveries are acknowledged and dropped. |
| `FOXTRAIL_MODEL_API_KEY` | no | Secret (optional key) | secret | For the drafting jobs (Enterprise knowledge layer). An administrator can also enter a key on Integrations. |
| `FOXTRAIL_MODEL_BASE_URL`, `FOXTRAIL_MODEL_ID` | no | `model.baseUrl`, `model.id` | `model_base_url`, `model_id` | Unset: Foxtrail's defaults (Anthropic's API, `claude-sonnet-5-5`). |
| `FOXTRAIL_ALTERNATE_HOST` | no | `alternateHost` | `alternate_host` | A second host name Foxtrail accepts. |
| `FOXTRAIL_DEVLAKE_URL` | set for you | | | EKS `http://<release>-devlake:8080`; ECS `http://devlake.<namespace>:8080`; Compose `http://devlake:8080`. |
| `FOXTRAIL_ZOEKT_URL` | set for you | | | `http://127.0.0.1:6070` (Compose: `http://zoekt:6070`). |
| `FOXTRAIL_DATA_DIR`, `FOXTRAIL_PORT`, `CTAGS_COMMAND` | set for you | | | `/data`, `8000`, `/usr/bin/universal-ctags`. The image sets the same values; the templates repeat them so you can see them. |
| `FOXTRAIL_SCHEDULER_ENABLED` | set for you | | | `true`: the one copy runs the timers. |
| `FOXTRAIL_DEVLAKE_SCHEMA` | no | `devlake.schema` | `devlake_schema` | `devlake`. |
| `FOXTRAIL_DELIVERY_COLLECT_CRON`, `FOXTRAIL_DELIVERY_SYNC_MINUTES` | no | `delivery.collectCron`, `delivery.syncMinutes` | `delivery_collect_cron`, `delivery_sync_minutes` | When DevLake collects (cron, UTC; default `0 */6 * * *`) and how often Foxtrail copies its data (default 60 minutes). |
| `FOXTRAIL_USAGE_RETENTION_DAYS`, `FOXTRAIL_PRODUCTS_ENABLED`, `FOXTRAIL_AI_ATTRIBUTION_ENABLED` | no | `usageRetentionDays`, `productsEnabled`, `aiAttributionEnabled` | `usage_retention_days`, `products_enabled`, `ai_attribution_enabled` | Unset: Foxtrail's defaults. |
| Any other `FOXTRAIL_*` delivery, metrics, flow, investment, quality, AI or story setting | no | `env` | `environment` | Each organization can change these on Settings; the environment only sets the starting value. Foxtrail's own Docs list them: Administration > Deployment > Environment variables, at `<your public URL>/docs`. |

Not passed, and why:

- `FOXTRAIL_ENTERPRISE`: no longer read. The license key carries the edition.
- `FOXTRAIL_DIRECTORY_DATABASE_URL`, `FOXTRAIL_DATABASE_SERVERS`, `FOXTRAIL_CODE_NODES`, `FOXTRAIL_ORG_POOL_MAX`, `FOXTRAIL_GITHUB_APP_CLIENT_ID`, `FOXTRAIL_GITHUB_APP_CLIENT_SECRET`: several organizations only. With one organization every installation of the App is used.
- `FOXTRAIL_DEV_ADMIN`: localhost development only.
- `FOXTRAIL_DEVLAKE_WEBHOOK_KEY`: used only by Foxtrail's synthetic data loader. The delivery webhook key is kept in Foxtrail's database.
- `FOXTRAIL_ZOEKT_GIT_INDEX`, `FOXTRAIL_CHANGELOG_DIR`: set by the image.
- `FOXTRAIL_DEVLAKE_DATABASE_URL`: only for a DevLake in another database. Possible through `secretEnv` or `secret_env_names`.

### DevLake

| Setting | Where | Notes |
| --- | --- | --- |
| `DB_URL` | Secret `foxtrail-devlake` (`devlake.secretName`) or the secret `devlake_secret_arn` | `postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake` |
| `ENCRYPTION_SECRET` | the same | Encrypts the tool tokens DevLake stores. Set it once, back it up, never change it. |
| `PLUGIN_DIR`, `REMOTE_PLUGIN_DIR`, `MODE`, `LOGGING_DIR`, `TZ` | set for you | `bin/plugins`, `python/plugins`, `release`, `/app/logs`, `UTC` |

DevLake's image is `apache/devlake:v1.0.3-beta18` (`devlake.image` on EKS, `devlake_image` on ECS). You never open DevLake's own screens: Foxtrail sets DevLake up through its API when an administrator adds delivery tools on Integrations.

### Collector

| Setting | Where | Notes |
| --- | --- | --- |
| `collector.enabled`, `collector.config` | chart values | Off by default. `config` is `foxtrail`, `datadog` or `newrelic`. |
| `collector_enabled`, `collector_config` | ECS variables | The same. |
| `FOXTRAIL_OTEL_TOKEN` | Secret `foxtrail-collector` (`collector.secretName`) or `collector_secret_arn` | An ingestion token from Foxtrail. |
| `DD_API_KEY` | the same | With `datadog`. |
| `NEW_RELIC_LICENSE_KEY` | the same | With `newrelic`. |
| `DD_SITE`, `NEW_RELIC_OTLP_ENDPOINT` | `collector.env` or `collector_environment` | Default `datadoghq.com` and `https://otlp.nr-data.net` (EU accounts: `https://otlp.eu01.nr-data.net`). |
| `FOXTRAIL_PUBLIC_URL` | set for you | The Collector sends to Foxtrail's public address. |

## Agent telemetry

Foxtrail takes your coding agents' OpenTelemetry traces and logs at `<your public URL>/api/otel` (OTLP over HTTP, protobuf or JSON, optionally gzip, at most 5 MB per request after decompression; no gRPC), with an ingestion token as the bearer token.

Agents that can reach Foxtrail's address may send to it directly, with the standard OpenTelemetry settings:

```sh
OTEL_EXPORTER_OTLP_ENDPOINT=https://foxtrail.acme.example.com/api/otel
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
OTEL_EXPORTER_OTLP_HEADERS="Authorization=Bearer <ingestion token>"
```

The Collector is for sending the same telemetry to a second tool as well, such as the observability tool you already pay for. The three files in `collector/` are complete Collector configurations, checked against `otel/opentelemetry-collector-contrib:0.166.0`:

- `foxtrail.yaml`: traces and logs to Foxtrail only. Foxtrail answers metrics but stores none, so this file has no metrics pipeline; turn your agents' metrics export off, or use one of the other two files.
- `foxtrail-datadog.yaml`: the same, plus traces, logs and metrics to Datadog through the collector-contrib `datadog` exporter and connector. Datadog also accepts OTLP directly (the `otlphttp` exporter to `https://otlp.<your site>` with a `dd-api-key` header), which Datadog now recommends for new Collectors; switch to that if you prefer.
- `foxtrail-newrelic.yaml`: the same, plus traces, logs and metrics to New Relic over OTLP.

To set it up:

1. Start Foxtrail. As an administrator, open Integrations > Agent telemetry and create an ingestion token.
2. Store it as `FOXTRAIL_OTEL_TOKEN` in the Collector's secret (with the vendor key), and switch the Collector on: `values-collector.yaml` on EKS, `collector_enabled = true` on ECS, `docker compose --profile collector up -d` in the trial (choose the file with `COLLECTOR_CONFIG_FILE`).
3. Restart the Collector after changing its secret (`kubectl rollout restart deploy/foxtrail-collector -n foxtrail` on EKS; a new deployment of the service on ECS).
4. Point your agents at the Collector with the settings above, using its address: `http://foxtrail-collector.<namespace>:4318` on EKS, `http://collector.<namespace>:4318` on ECS (the `collector_otlp_http_endpoint` output), `http://localhost:4318` in the trial. gRPC is on 4317.

Privacy: the vendor pipelines delete prompt text, tool inputs and user identifiers before anything leaves for Datadog or New Relic (`prompt`, `tool_parameters`, `tool_input`, `user.email`, `user.id`, `user.account_uuid`, `gen_ai.input.messages`, `gen_ai.output.messages`, `gen_ai.system_instructions`, `enduser.id`). This is a starting list: review it against what your agents send before you switch the Collector on. Foxtrail's own pipeline keeps those attributes, because Foxtrail needs the git commit details in tool results; it drops everything else when the telemetry arrives.

The Collector on EKS and ECS sends to Foxtrail's public address rather than the in-cluster Service, because Foxtrail accepts only its public host name. In the Compose trial it sends to `http://app:8000`, a host name the trial's Foxtrail also accepts.

## Database setup

Foxtrail needs one PostgreSQL 16 database, `foxtrail`, with two roles:

- `foxtrail` owns the database. Foxtrail's migration step creates its own schemas (`delivery`, `metrics`, `people`, `product`, `review`, `usage`, `freshness`, `graph`, `activity`) and the tables in `public` at each start, and needs no extension.
- `foxtrail_devlake` owns the schema `devlake` in the same database. DevLake creates and migrates its own tables there.
- `foxtrail` is a member of `foxtrail_devlake`, so Foxtrail's delivery sync can read DevLake's tables.

`database/create.sql` creates all of it. Run it once, as your administrator (on RDS, the master user), against the `postgres` database. The two passwords are `psql` variables, so they are never written in a file:

```sh
psql "host=<your-db-host> dbname=postgres user=<admin> sslmode=require" \
  -v foxtrail_password='<password for foxtrail>' \
  -v devlake_password='<password for foxtrail_devlake>' \
  -f database/create.sql
```

Generate the passwords with `openssl rand -hex 24`: hex passwords need no URL encoding in the connection URLs below. Running the script again changes nothing except the two passwords.

On PostgreSQL 16 a user that is not a superuser, such as the RDS master user, may create a database or schema owned by another role only when it is a member of that role. The script therefore makes the user that runs it a member of `foxtrail` and `foxtrail_devlake`. You may revoke that afterwards (`REVOKE foxtrail, foxtrail_devlake FROM <admin>;`). The script also shows, commented out, how to stop every other role from connecting to `foxtrail`.

The connection URLs, which go into the secrets:

```text
FOXTRAIL_DATABASE_URL  postgresql://foxtrail:<password>@<host>:5432/foxtrail?sslmode=require
DB_URL (DevLake)       postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake
```

Foxtrail's migration step asks for TLS from any database host other than `localhost`, `127.0.0.1` or `postgres`, so the database must accept TLS. RDS does.

## Upgrading and rolling back

To upgrade, change the version and apply:

- EKS: install the newer chart from this repository (its `appVersion` is the Foxtrail version it was tested with), or set `image.tag`, then `helm upgrade foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml`.
- ECS: change the module's `ref` to the newer tag (or set `image_tag`), then `terraform apply`.
- Compose: change `FOXTRAIL_VERSION` in `.env`, then `docker compose up -d`.

**Before every upgrade, take a database snapshot.** The new container runs `foxtrail migrate` before it serves. A migration that fails stops the container before it serves anything, and its log says why. A migration lock left behind by a start that was killed is released at the next start.

**To roll back, restore the snapshot you took before the upgrade, then install the previous version.** Never start an older image on a database a newer version has migrated: Foxtrail refuses a database that is behind it, but not one that is ahead, so the older version would start and might misbehave. This is also why the ECS service's circuit breaker stops a failing deployment without rolling it back.

### One copy of Foxtrail

Foxtrail runs as exactly one copy. The chart has no replica setting and uses the `Recreate` strategy; the ECS service runs one task with a minimum healthy of 0 and a maximum of 100 percent. The old copy stops before the new one starts, so each upgrade has a short outage while the new copy migrates and starts.

The reason: every Foxtrail process runs the repository sync, and its "one sync at a time" lock is held inside the process. Two copies would sync at the same time and both write the git mirrors and the index under `/data`. More than one copy waits for a job queue in Foxtrail and for storage several copies can share.

### Health checks

- Load balancer and readiness: `GET /healthz`. It answers 200 when the database answers and zoekt answers within two seconds, and 503 with `{"check": "database"}` or `{"check": "zoekt"}` otherwise. A failing check takes Foxtrail out of the load balancer.
- Liveness and startup: `GET /livez` (`probes.livenessPath` on EKS, `liveness_path` on ECS). It answers while the process serves and checks neither the database nor zoekt, so their outage does not restart Foxtrail. The startup probe allows 15 minutes for the first migration (`probes.startupFailureThreshold`); ECS ignores failing checks for 900 seconds after a task starts (`health_check_grace_seconds`).
- zoekt: `/healthz` and `/readyz` on 127.0.0.1:6070, asked with `wget` from inside the container.
- DevLake: `GET /version` on 8080.

On ECS, a task the load balancer marks unhealthy for long enough is replaced, so a long database outage does restart the Foxtrail task there.

## Backups

Back up:

- **The PostgreSQL database.** It holds all of Foxtrail's data and DevLake's `devlake` schema. On RDS, keep automated backups with point-in-time recovery on.
- **`FOXTRAIL_SESSION_SECRET`** and DevLake's **`ENCRYPTION_SECRET`**. Without them, the connection values Foxtrail stores and the tool tokens DevLake stores cannot be read.
- **The license key and the GitHub App's private key.** Both can be issued again, but keep them.

`/data` does not need a backup. It holds only git mirrors of your GitHub repositories (`/data/repos/...`) and the search index built from them (`/data/index`). When a mirror is missing, the next sync clones it again; every sync re-indexes every repository in scope; after each run Foxtrail corrects what it records as indexed to what zoekt serves. EBS snapshots or EFS backups are optional, for a faster recovery only.

After losing `/data`, press "Run now" on Code > Repositories. Until that sync finishes, code search, `list_commits`, `get_diff` and the features that read mirrors (line-level rework, deploy ancestry, decision discovery, review evidence) have no or partial results. The only data that cannot come back is a repository GitHub no longer has or the App can no longer read, which leaves the index anyway, and the synthetic demo's repositories, which are for trials only.

### Storage on ECS

The ECS module keeps `/data` on EFS, because EFS is the only persistent storage a Fargate task can mount that survives the task being replaced, possibly in another Availability Zone. Fargate's EBS support creates a new volume for each task, and a task's own storage is lost at every deploy, which would mean cloning and indexing every repository again on each upgrade. Both containers mount the same EFS access point as uid 1000, so no host setup is needed.

The cost is slower disk for `git` and indexing than a local EBS volume. zoekt notices new index files within a minute at worst. If the first full sync of a large estate is too slow (see Sync activity in Foxtrail), tell us: an EC2 variant with an EBS volume is the planned follow-up.

## Troubleshooting

Start with the `foxtrail` container's log: `kubectl logs -n foxtrail deploy/foxtrail -c foxtrail` on EKS, the `/ecs/<name>/foxtrail` log group on ECS, `docker compose logs app` in the trial.

**A list of configuration errors at start.** Foxtrail checks every setting at once and stops with `Invalid Foxtrail configuration:` followed by one line per problem. Fix them all and start again. On ECS, a task that stops with `ResourceInitializationError` and a secrets message means the secret lacks a key that `secret_env_names` names.

**A failed migration.** The container stops before serving and the log ends with Liquibase's error. On EKS the pod restarts; on ECS the deployment fails and the previous task keeps running. Check that `FOXTRAIL_DATABASE_URL` reaches the database and that `foxtrail` owns database `foxtrail` ([Database setup](#database-setup)). If you need to roll back, follow [Upgrading and rolling back](#upgrading-and-rolling-back).

**"Bad Host header."** (400) The host name in the browser is not the one in `FOXTRAIL_PUBLIC_URL`. Use the public address, set `FOXTRAIL_ALTERNATE_HOST` for one second name, and make sure nothing in front of Foxtrail rewrites the `Host` header.

**`/healthz` answers 503 with `"check": "database"`.** Foxtrail cannot reach PostgreSQL: check the database's security group (the ECS module can add the rule with `database_security_group_id`), the password in the URL, and that the database accepts TLS.

**`/healthz` answers 503 with `"check": "zoekt"`.** The zoekt container is not running or not answering yet; see its log (`-c zoekt` on EKS, stream prefix `zoekt` on ECS). zoekt loads every index file at start, which takes a while on a large index.

**Liveness probe fails with 404 on `/livez`.** The image is older than the first release with `/livez`. Use the image tag this repository names, or set `probes.livenessPath: /healthz` (EKS) or `liveness_path = "/healthz"` (ECS) until you upgrade.

**Permission denied on `/data`.** Both containers run as uid and gid 1000 and need to own `/data`. On EKS the pod's `fsGroup: 1000` takes care of a new EBS volume; an existing claim (`persistence.existingClaim`) from elsewhere may need its files given to 1000:1000. On ECS the module's access point does it. In the trial, a bind mount you put in place of the named volume must be owned by 1000:1000.

**DevLake cannot reach the database.** DevLake's log shows connection or permission errors. Check `DB_URL`: `sslmode=require` for RDS, `search_path=devlake` present, the role `foxtrail_devlake` with its own password (URL-encoded if it is not hex), and the database security group admitting DevLake.

**The Test button for a delivery tool cannot reach DevLake.** Foxtrail reaches DevLake at `FOXTRAIL_DEVLAKE_URL`. Check that the DevLake pod or task is running and healthy; on EKS with `networkPolicy.enabled`, that the policy admits the Foxtrail pod; on ECS, that the VPC has DNS resolution and DNS host names on (Cloud Map needs them).

**DevLake's tool tokens cannot be read after `ENCRYPTION_SECRET` changed.** Put the old value back. If it is lost, enter each tool's token again on Integrations.

**Microsoft sign-in says the redirect URI does not match.** The Entra app registration's redirect URI must be exactly `<FOXTRAIL_PUBLIC_URL>/auth/callback`, with the same scheme and host name as the public address.

**GitHub webhooks do not arrive.** With an internal load balancer GitHub cannot reach Foxtrail; repositories refresh on the schedule instead. With an internet-facing one, check the App's Recent Deliveries: 401 "refused: the signature is not the App's" means `FOXTRAIL_GITHUB_WEBHOOK_SECRET` differs from the App's webhook secret; deliveries acknowledged with nothing happening mean the secret is unset.

**The license check-in fails.** Settings > License shows the last check-in and why it failed. Foxtrail needs outbound HTTPS to the check-in address inside the key, from the Foxtrail container; set `HTTPS_PROXY` if your network requires a proxy. A failed check-in changes nothing at once; Foxtrail retries and warns administrators well before it matters.

**The Collector logs errors from Foxtrail.**

- 401: the ingestion token is missing or wrong. Create a new one on Integrations > Agent telemetry and update `FOXTRAIL_OTEL_TOKEN`.
- 404: agent telemetry is switched off for the organization; switch it on on Integrations > Agent telemetry. A 404 for every path can also mean `FOXTRAIL_PUBLIC_URL` has a path or a trailing slash.
- 413: a request was over 5 MB after decompression. Lower `send_batch_max_size` of the `batch` processor.
- 415: the request was neither protobuf nor JSON. Keep `encoding: proto` on the `otlphttp/foxtrail` exporter.

## Getting a license key

Every installation needs a key, Core included. Get one at [licensing.foxtrail.tech](https://licensing.foxtrail.tech):

- **Core** is free: sign up at [licensing.foxtrail.tech/core](https://licensing.foxtrail.tech/core) with your work email and open the link it sends. The key is on that page and in your inbox.
- **Enterprise**, which adds single sign-on, custom roles, the MCP usage audit, audience views and the knowledge layer, is paid per contributor, monthly or yearly: buy it at [licensing.foxtrail.tech/buy](https://licensing.foxtrail.tech/buy). The key is on the page as soon as the payment goes through, and in your inbox.
- **Your licenses** ([licensing.foxtrail.tech/licenses](https://licensing.foxtrail.tech/licenses)) shows your keys again, upgrades Core to Enterprise and opens the billing portal.

Prices and terms are at [foxtrail.tech](https://foxtrail.tech). Questions: support@foxtrail.tech.

A key is one line of text. Store it as `FOXTRAIL_LICENSE_KEY` in Foxtrail's secret (or as `secrets/license.key` in the trial). When a renewed key arrives, Settings > License shows it with the sentence to put it in the secret; replace the value and restart Foxtrail.

## Versions and support

| This repository | Foxtrail image | DevLake | Collector | PostgreSQL |
| --- | --- | --- | --- | --- |
| 0.1.0 | 0.2.0 | v1.0.3-beta18 | 0.166.0 | 16 |

The chart's `version` is this repository's release, and the git tag is `v<version>`. The chart's `appVersion` is the Foxtrail image tag the release was tested with; the ECS module's `image_tag` default and the Compose file's `FOXTRAIL_VERSION` default are the same. Each release has an entry in `CHANGELOG.md` with the versions it was tested with and anything you must do when upgrading.

The Foxtrail image is published on GitHub Container Registry as `ghcr.io/zweifel-dev/foxtrail`, which the templates use by default. Each Foxtrail release has its own version tag (for example `0.2.0`); use those in production. The `main` tag follows Foxtrail's newest build and is for trying changes before a release, never for production. To pull through your own registry instead, mirror the image and set `imagePullSecrets` on EKS, `repository_credentials_arn` on ECS, or `docker login` before the trial.

Questions and problems: see `CONTRIBUTING.md`.

`make check` runs every static check of the templates (lint, render, schemas, Terraform, Compose, Collector configuration), and `make smoke-compose` and `make smoke-kind` run the real image under Compose and in a kind cluster. They need only Docker (on Windows, WSL 2 with Docker Desktop); `make help` lists them.

## License of this repository

The templates in this repository are licensed under the Apache License 2.0 (`LICENSE`). That license covers this repository only. It does not cover the Foxtrail image, which you use under its own terms and with a license key.
