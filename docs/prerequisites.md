# Prerequisites

## AWS

For EKS:

- An EKS cluster (1.34 or later) with amd64 nodes.
- The [AWS Load Balancer Controller](https://docs.aws.amazon.com/eks/latest/userguide/aws-load-balancer-controller.html), for the Ingress.
- The [Amazon EBS CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) and a gp3 StorageClass. New clusters have none: `examples/eks/storageclass-gp3.yaml` is one.
- Private subnets with outbound HTTPS (a NAT gateway), see [Outbound access](#outbound-access).

For ECS:

- A VPC with private subnets in at least two Availability Zones and outbound HTTPS (a NAT gateway). The module creates the ECS cluster (or uses yours), the load balancer, security groups, the EFS file system, Cloud Map names and log groups.

For both:

- **PostgreSQL 16.** Foxtrail and DevLake were tested on 16. RDS for PostgreSQL is recommended, with automated backups on. See [Database setup](database.md).
- **A TLS certificate** in AWS Certificate Manager for Foxtrail's host name, such as `foxtrail.acme.example.com`, and a DNS record you can point at the load balancer. Foxtrail refuses any public address that is not `https://`.

## GitHub App

Foxtrail reads your repositories through a GitHub App that you create in your GitHub organization (Settings > Developer settings > GitHub Apps) and install on the repositories Foxtrail should index.

- Repository permissions: **Metadata** read and **Contents** read, for code search. If DevLake collects GitHub data through the same App, also **Pull requests**, **Issues**, **Actions** and **Deployments** read.
- Webhook: URL `<your Foxtrail address>/api/webhooks/github`, a secret of your choice (it becomes `FOXTRAIL_GITHUB_WEBHOOK_SECRET`), events **Push**, **Repository**, **Installation repositories** and **Installation**. With an internal load balancer GitHub cannot reach the webhook; see [Network and TLS](#network-and-tls).
- Keep the App's id and download a private key (a `.pem` file).

## License key

Foxtrail needs a license key: see [Getting a license key](license-key.md). The key also names the address Foxtrail checks in with once a day.

## Outbound access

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

## Network and TLS

The load balancer is **internal** by default: only your network reaches Foxtrail. GitHub then cannot deliver webhooks (`POST /api/webhooks/github`), so repositories refresh on the schedule instead (every 24 hours by default) and when someone presses "Run now" on Code > Repositories. Everything else works. To receive webhooks, make the load balancer internet-facing (`ingress.scheme: internet-facing` on EKS, `alb_internal = false` on ECS) and limit who reaches it with your own rules.

Foxtrail accepts requests only for the host name in its public address (and `FOXTRAIL_ALTERNATE_HOST`). `/healthz` is exempt, so the load balancer may probe with the target's address as `Host`.
