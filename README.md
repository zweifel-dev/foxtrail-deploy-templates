# Foxtrail deploy

Templates for running Foxtrail on your own AWS account: a Helm chart for Amazon EKS, a Terraform module for Amazon ECS on Fargate, a Docker Compose file for a one-machine trial, and OpenTelemetry Collector configurations for sending your coding agents' telemetry to Foxtrail and, if you want, to Datadog or New Relic.

Foxtrail gives coding assistants your organization's engineering context: it indexes your GitHub repositories, keeps a reviewed layer of knowledge about them, and serves both to Claude Code, Cursor and any other MCP client over one MCP endpoint, with a web UI for people. It also measures delivery from your GitHub, Jira, CI/CD and incident data, which Apache DevLake collects for it.

This guide is for a platform engineer who knows Kubernetes or ECS but has not seen Foxtrail before. You clone this repository, fill in your own values and apply. Every example uses the made-up company `acme`, the domain `example.com` and the AWS documentation account id `111122223333`; replace them with yours.

This repository installs one Foxtrail organization. Running several organizations on one Foxtrail (`FOXTRAIL_DIRECTORY_DATABASE_URL`, `FOXTRAIL_DATABASE_SERVERS`, `FOXTRAIL_CODE_NODES`, a DevLake and a search server per organization) is how Zweifel Tech runs its hosted service; it is not supported by these templates.

Contents:

- [What runs](#what-runs)
- [Prerequisites](#prerequisites)
- [Database setup](#database-setup)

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
