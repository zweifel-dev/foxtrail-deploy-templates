# Foxtrail deploy templates

Templates to run [Foxtrail](https://foxtrail.tech) yourself: a Helm chart, the container images, a Docker Compose trial and OpenTelemetry Collector configurations. Examples use the made-up company `acme` and the domain `example.com`; replace them with yours.

## Pick your path

| You want to | Guide |
| --- | --- |
| Install with the Helm chart on any Kubernetes | [Install on Kubernetes](docs/kubernetes.md) |
| Run the containers on any container platform | [Run the containers](docs/containers.md) |
| Try Foxtrail on one machine with Docker Compose | [Try Foxtrail on one machine](docs/compose-trial.md) |
| Not run it yourself | Email support@foxtrail.tech |

## What you need

- Kubernetes 1.30 or later with amd64 nodes, or a platform that runs containers. The trial needs only Docker.
- PostgreSQL 16 from any provider: [Database setup](docs/database.md).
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

For using Foxtrail once it runs, see [foxtrail.tech/docs](https://foxtrail.tech/docs/) or `<your Foxtrail address>/docs`. These templates install one Foxtrail organization.

## Versions and support

| This repository | Foxtrail image | DevLake | Collector | PostgreSQL |
| --- | --- | --- | --- | --- |
| 0.1.0 | 0.2.0 | v1.0.3-beta18 | 0.166.0 | 16 |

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
