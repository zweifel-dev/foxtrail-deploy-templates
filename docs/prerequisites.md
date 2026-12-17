# Prerequisites

## Infrastructure

- **A place to run containers:** Kubernetes 1.30 or later with amd64 nodes ([Helm chart](kubernetes.md)), or any platform that runs OCI images ([Run the containers](containers.md)). The [trial](compose-trial.md) needs only Docker.
- **PostgreSQL 16** that accepts TLS, such as your cloud's managed PostgreSQL, with backups on: [Database setup](database.md).
- **A host name, a DNS record and a TLS certificate**, such as `foxtrail.acme.example.com`. Foxtrail refuses a public address that isn't `https://`.
- **A persistent volume** for `/data` (ReadWriteOnce on Kubernetes): [Sizing](architecture.md#sizing).

## GitHub App

Create a GitHub App in your organization (**Settings > Developer settings > GitHub Apps**) and install it on the repositories Foxtrail should index.

- **Repository permissions:** **Metadata** read and **Contents** read. To collect delivery data from GitHub through the same App, also **Pull requests**, **Issues**, **Actions** and **Deployments** read.
- **Webhook:** URL `<your Foxtrail address>/api/webhooks/github`, a secret of your choice (it becomes `FOXTRAIL_GITHUB_WEBHOOK_SECRET`), events **Push**, **Repository**, **Installation repositories** and **Installation**.
- Note the App's id and download a private key (`.pem`).

## License key

Start with a 30-day trial: [Getting a license key](license-key.md).

## Outbound access

Allow outbound HTTPS (443):

| From | To | Why |
| --- | --- | --- |
| Foxtrail | `api.github.com`, `github.com` | GitHub App tokens, cloning and fetching repositories |
| Foxtrail | the check-in address inside your license key | the daily license check-in |
| Foxtrail | `api.anthropic.com` (or your `FOXTRAIL_MODEL_BASE_URL`) | only when a model key is set, for the drafting jobs |
| Foxtrail | `login.microsoftonline.com` | only with Microsoft sign-in |
| Foxtrail's delivery collector | each tool it collects from: `api.github.com`, your Jira site, your Jenkins, `api.pagerduty.com` | collecting delivery data |
| Collector | Foxtrail's public address; Datadog (`*.datadoghq.com` for your site) or New Relic (`otlp.nr-data.net`) | sending agent telemetry |

Foxtrail honors `HTTPS_PROXY` and `NO_PROXY`. Air-gapped installs aren't supported: the license needs its daily check-in.

## Inbound access

- If GitHub can't reach Foxtrail, webhooks don't arrive. Repositories then refresh on the schedule (every 24 hours by default) or with **Run now** on **Code > Repositories**. Everything else works.
- Foxtrail accepts only the host name in its public address and `FOXTRAIL_ALTERNATE_HOST`. `/healthz` is exempt, so a load balancer may probe it by IP.
