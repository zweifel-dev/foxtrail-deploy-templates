# Foxtrail deploy templates

Templates for running Foxtrail on your own AWS account: a Helm chart for Amazon EKS, a Terraform module for Amazon ECS on Fargate, a Docker Compose file for a one-machine trial, and OpenTelemetry Collector configurations for sending your coding agents' telemetry to Foxtrail and, if you want, to Datadog or New Relic.

[Foxtrail](https://foxtrail.tech) follows each change from ticket to production and shows how many held up, with and without AI tools like Copilot, Cursor and Claude Code. It also gives coding assistants your organization's engineering context: it indexes your GitHub repositories and serves them to Claude Code, Cursor and any other MCP client over one MCP endpoint, with a web UI for people. Delivery data comes from your GitHub, Jira, CI/CD and incident tools through Apache DevLake, which these templates run next to it.

These docs are for a platform engineer who knows Kubernetes or ECS but hasn't seen Foxtrail before. You clone this repository, fill in your own values and apply. Every example uses the made-up company `acme`, the domain `example.com` and the AWS documentation account id `111122223333`; replace them with yours.

## Pick your path

| You want to | Use | Guide |
| --- | --- | --- |
| Run Foxtrail on Kubernetes | The Helm chart in `charts/foxtrail` | [Install on Amazon EKS](docs/eks.md) |
| Run Foxtrail without managing a cluster | The Terraform module in `terraform/ecs` | [Install on Amazon ECS](docs/ecs.md) |
| Try Foxtrail on one machine first | Docker Compose in `compose` | [Try Foxtrail on one machine](docs/compose-trial.md) |
| Not run it yourself | Hosting by Zweifel Tech | Email support@foxtrail.tech |

The chart and the module run the same containers: Foxtrail with its code search (zoekt) in one pod or task, DevLake beside it, and an optional Collector, all against your own PostgreSQL 16. [What runs](docs/architecture.md) has the diagram, the ports and the sizes the templates start from.

## What you need

- An AWS account with an EKS cluster (amd64 nodes) or a VPC for ECS, a TLS certificate in ACM and a DNS name. The Compose trial needs only a machine with Docker.
- PostgreSQL 16, such as RDS for PostgreSQL. One script creates the database and roles: [Database setup](docs/database.md).
- A GitHub App in your GitHub organization, so Foxtrail can read your repositories.
- A license key. Start with a 30-day trial: [Getting a license key](docs/license-key.md).

[Prerequisites](docs/prerequisites.md) lists each one, the outbound network access Foxtrail needs, and what an internal load balancer changes.

## Documentation

| Page | What's in it |
| --- | --- |
| [What runs](docs/architecture.md) | The parts, how they connect, ports and sizing. |
| [Prerequisites](docs/prerequisites.md) | AWS, the GitHub App, the license key, outbound access, network and TLS. |
| [Install on Amazon EKS](docs/eks.md) | The Helm chart, step by step. |
| [Install on Amazon ECS](docs/ecs.md) | The Terraform module, step by step. |
| [Try Foxtrail on one machine](docs/compose-trial.md) | The Docker Compose trial. |
| [Configuration reference](docs/configuration.md) | Every setting the templates pass, for Foxtrail, DevLake and the Collector. |
| [Database setup](docs/database.md) | Creating the database and roles, and the connection URLs. |
| [Agent telemetry](docs/agent-telemetry.md) | The Foxtrail SDK, sending OpenTelemetry directly, and the Collector. |
| [Upgrades, health checks and backups](docs/operations.md) | Upgrading, rolling back, why there is one copy, health checks, what to back up. |
| [Troubleshooting](docs/troubleshooting.md) | Configuration errors, migrations, health checks, DevLake, sign-in, webhooks, the license check-in, the Collector. |
| [Getting a license key](docs/license-key.md) | The trial, plans, putting the key in place, the daily check-in. |

Foxtrail's own documentation, for using and administering Foxtrail once it runs, is at [foxtrail.tech/docs](https://foxtrail.tech/docs/) and inside your installation at `<your Foxtrail address>/docs`. The [developer guide](https://foxtrail.tech/docs/developers/overview) covers the Foxtrail SDK, for sending your agents' runs to Foxtrail.

This repository installs one Foxtrail organization. Running several organizations on one Foxtrail is how Zweifel Tech runs its hosted service; these templates don't support it.

## Versions and support

| This repository | Foxtrail image | DevLake | Collector | PostgreSQL |
| --- | --- | --- | --- | --- |
| 0.1.0 | 0.2.0 | v1.0.3-beta18 | 0.166.0 | 16 |

The chart's `version` is this repository's release, and the git tag is `v<version>`. The chart's `appVersion` is the Foxtrail image tag the release was tested with; the ECS module's `image_tag` default and the Compose file's `FOXTRAIL_VERSION` default are the same. Each release has an entry in [CHANGELOG.md](CHANGELOG.md) with the versions it was tested with and anything you must do when upgrading. Pin a tag (for example `?ref=v0.1.0` for the ECS module) rather than following `main`.

The Foxtrail image is published on GitHub Container Registry as `ghcr.io/zweifel-dev/foxtrail`, which the templates use by default. Each Foxtrail release has its own version tag (for example `0.2.0`); use those in production. The `main` tag follows Foxtrail's newest build and is for trying changes before a release, never for production. To pull through your own registry instead, mirror the image and set `imagePullSecrets` on EKS, `repository_credentials_arn` on ECS, or `docker login` before the trial.

`make check` runs every static check of the templates (lint, render, schemas, Terraform, Compose, Collector configuration), and `make smoke-compose` and `make smoke-kind` run the real image under Compose and in a kind cluster. They need only Docker (on Windows, WSL 2 with Docker Desktop); `make help` lists them.

## Getting help

- **A question or a problem with the templates:** open an issue in this repository. [CONTRIBUTING.md](CONTRIBUTING.md) says what to include.
- **A security problem:** don't open an issue. Email support@foxtrail.tech; see [foxtrail.tech/security](https://foxtrail.tech/security#report).
- **Plans, license keys and hosting:** support@foxtrail.tech.

## License of this repository

The templates in this repository are licensed under the Apache License 2.0 ([LICENSE](LICENSE)). That license covers this repository only. It does not cover the Foxtrail image, which you use under its own terms and with a license key.
