# Foxtrail deploy templates

Ready-made templates to run [Foxtrail](https://foxtrail.tech) yourself. Pick where it runs and a size, fill in a few values, and apply. The templates generate the passwords and secrets for you; what you bring is a license key and your GitHub App's private key. Examples use the made-up company `acme` and the domain `example.com`; replace them with yours.

## Pick a template

| Where you run | Template | What it sets up | Sizes |
| --- | --- | --- | --- |
| Any Kubernetes cluster | [generic/kubernetes](generic/kubernetes/) | The Helm chart, its Secrets, optionally PostgreSQL in the cluster | small, medium, large |
| One Linux machine, anywhere | [generic/docker-vm](generic/docker-vm/) | Docker, Foxtrail, Caddy with a certificate, nightly database dumps | small, medium |
| Amazon EKS | [aws/eks](aws/eks/) | RDS for PostgreSQL 16 and an ACM certificate (Terraform), Helm values for the AWS Load Balancer Controller | small, medium, large |
| Amazon ECS on Fargate | [aws/ecs-fargate](aws/ecs-fargate/) | Network (optional), ECS on Fargate, load balancer with an ACM certificate, EFS, RDS for PostgreSQL 16, generated secrets | small, medium, large |
| Amazon ECS on EC2 instances | [aws/ecs-ec2](aws/ecs-ec2/) | The same, with the tasks on an Auto Scaling group of ECS-optimized instances | small, medium, large |
| One VM on Amazon EC2 | [aws/ec2-vm](aws/ec2-vm/) | An Ubuntu VM with Docker, a data disk with daily snapshots, an Elastic IP, Session Manager instead of SSH, optionally RDS for PostgreSQL 16 | small, medium |
| Google Kubernetes Engine (Autopilot or Standard) | [gcp/gke](gcp/gke/) | Cloud SQL for PostgreSQL 16, a static IP, Secret Manager secrets, Helm values with a Google-managed certificate | small, medium, large |
| One Compute Engine VM | [gcp/compute-engine-vm](gcp/compute-engine-vm/) | An Ubuntu VM with Docker, a data disk with daily snapshots, a static IP, Secret Manager secrets, optionally Cloud SQL | small, medium |
| Azure Kubernetes Service (AKS) | [azure/aks](azure/aks/) | PostgreSQL 16 Flexible Server in the cluster's VNet, a Key Vault for the application routing certificate, Helm values | small, medium, large |
| Azure Container Apps | [azure/container-apps](azure/container-apps/) | A Container Apps environment and VNet, an NFS file share for `/data`, PostgreSQL 16 Flexible Server, Key Vault with every generated secret | small, medium, large |
| One Azure VM | [azure/vm](azure/vm/) | An Ubuntu VM with Docker, its data disk, a daily backup, a static IP, optionally PostgreSQL 16 Flexible Server | small, medium |
| Just trying it on a laptop | [Try Foxtrail on one machine](docs/compose-trial.md) | The Compose trial | |
| Not running it yourself | Hosted Foxtrail | Email support@foxtrail.tech | |

Google Cloud Run has no template: [why](gcp/cloud-run.md).

[SIZES.md](SIZES.md) says which size fits your team: `small` up to 50 seats, `medium` up to 250, `large` up to 1,000. Every template starts from the same parts ([What runs](docs/architecture.md)): Foxtrail with its code search, Apache DevLake beside it, and PostgreSQL 16.

The guides in [docs/](docs/) cover the same install without a template, for any Kubernetes cluster ([Install on Kubernetes](docs/kubernetes.md)) or container platform ([Run the containers](docs/containers.md)).

## What you need

- A place to run it: a Kubernetes 1.30 or later cluster with amd64 nodes, a container platform, or one Linux machine. The trial needs only Docker.
- PostgreSQL 16 from any provider ([Database setup](docs/database.md)), or the one the generic templates can run for you.
- A GitHub App in your GitHub organization.
- A TLS certificate and a DNS name for Foxtrail.
- A license key. Start with a 30-day trial: [Getting a license key](docs/license-key.md).

Details are in [Prerequisites](docs/prerequisites.md).

## Documentation

| Page | What's in it |
| --- | --- |
| [What runs](docs/architecture.md) | The parts, ports and sizing. |
| [Prerequisites](docs/prerequisites.md) | Infrastructure, the GitHub App, outbound and inbound access. |
| [Install on Kubernetes](docs/kubernetes.md) | The Helm chart, step by step. |
| [Run the containers](docs/containers.md) | Images, ports, volumes and health checks for any container platform. |
| [Try Foxtrail on one machine](docs/compose-trial.md) | The Docker Compose trial. |
| [Configuration reference](docs/configuration.md) | Every setting, for Foxtrail, DevLake and the Collector. |
| [Database setup](docs/database.md) | The database, roles and connection URLs. |
| [Agent telemetry](docs/agent-telemetry.md) | The Foxtrail SDK, OpenTelemetry and the Collector. |
| [Upgrades, health checks and backups](docs/operations.md) | Upgrading, rolling back, health checks, backups. |
| [Troubleshooting](docs/troubleshooting.md) | Common errors and their fixes. |
| [Getting a license key](docs/license-key.md) | The trial, plans and the daily check-in. |

For using Foxtrail once it runs, see [docs.foxtrail.tech](https://docs.foxtrail.tech/) or `<your Foxtrail address>/docs`. These templates install one Foxtrail organization.

## Versions and support

| This repository | Foxtrail image | DevLake | Collector | PostgreSQL |
| --- | --- | --- | --- | --- |
| 0.2.0 | 0.2.0 | v1.0.3-beta18 | 0.166.0 | 16 |

- The chart's `version` is this repository's release; the git tag is `v<version>`. The chart's `appVersion` is the Foxtrail image tag it was tested with.
- The Foxtrail image is `ghcr.io/zweifel-dev/foxtrail`. Pin a version tag, such as `0.2.0`, in production. The `main` tag follows the newest build and is not for production.
- To pull through your own registry, mirror the image and set `imagePullSecrets` in the chart, or run `docker login` before the trial.
- [CHANGELOG.md](CHANGELOG.md) lists each release's tested versions and upgrade steps.
- `make check` runs the static checks; `make smoke-compose` and `make smoke-kind` run the image. They need only Docker. `make help` lists them.

## Getting help

- **A problem with the templates:** open an issue. [CONTRIBUTING.md](CONTRIBUTING.md) says what to include.
- **A security problem:** don't open an issue. Email support@foxtrail.tech; see [foxtrail.tech/security](https://foxtrail.tech/security#report).
- **Plans, license keys and hosting:** support@foxtrail.tech.

## License of this repository

The templates are licensed under the Apache License 2.0 ([LICENSE](LICENSE)). That license covers this repository only, not the Foxtrail image, which you use under its own terms and with a license key.
