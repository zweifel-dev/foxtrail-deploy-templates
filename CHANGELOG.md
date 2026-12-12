# Changelog

One entry per release of this repository. The chart's `version` is the release number; the git tag is `v<version>`.

## Unreleased

- **A catalog of templates.** The README opens with a "Pick a template" table. New templates: [generic/kubernetes](generic/kubernetes/) (any cluster; `setup.sh` creates the Secrets and can run PostgreSQL in the cluster) and [generic/docker-vm](generic/docker-vm/) (one Linux machine; `install.sh` installs Docker, generates every secret, puts Caddy in front and dumps the database nightly).
- **Sizes.** The chart's new `size` value (`small`, `medium`, `large`) sets the requests, limits and `/data` size; see [SIZES.md](SIZES.md). `small` equals 0.1.0's defaults. `resources`, `devlake.resources` and `persistence.size` now default to empty and override the size part by part. Upgrading: values files that set them keep working.
- **Database set-up without a separate step.** The chart's `databaseInit.enabled` runs `database/create.sql` in an init container with the administrator's URL from the Secret. `generic/kubernetes/setup.sh --database-host` and `generic/docker-vm/install.sh --database-host` need only the server and its administrator; they generate the role passwords.
- **Ingress presets.** `ingress.preset` writes the settings for a cloud's own controller: `aws-alb` (also chosen by `className: alb`), `gke` (GKE Ingress with a Google-managed certificate, an HTTPS redirect and container-native load balancing) and `azure-app-routing` (AKS application routing with a Key Vault certificate).
- The chart's ingress works with any ingress controller. New values: `ingress.className` (empty uses the cluster's default class), `ingress.annotations` and `ingress.tlsSecretName` (the TLS Secret for `publicUrl`'s host). The AWS Load Balancer Controller annotations, `ingress.scheme` and `ingress.certificateArn` apply only with `className: alb`. Upgrading from 0.1.0 on EKS: set `ingress.className: alb`, as `examples/eks/values*.yaml` now do.
- The docs are rewritten for any Kubernetes cluster ([Install on Kubernetes](docs/kubernetes.md)), any container platform ([Run the containers](docs/containers.md)) and Docker Compose. They are shorter.
- The AWS guides moved next to their examples: `docs/eks.md` to [examples/eks/README.md](examples/eks/README.md) and `docs/ecs.md` to [aws/ecs-fargate/README.md](aws/ecs-fargate/README.md).
- The README is now a short overview with a "pick your path" table, and the guides are in `docs/`, one page each.
- License keys: every installation starts with a 30-day trial, and plans are priced per seat. See [Getting a license key](docs/license-key.md).
- Agent telemetry starts with the Foxtrail SDK, the simplest way to send it from agent frameworks.

## 0.1.0

Tagged `v0.1.0`.

First release: a Helm chart for EKS, a Terraform module for ECS on Fargate, a Docker Compose trial, the database script and three OpenTelemetry Collector configurations.

Tested with:

| Component | Version |
|---|---|
| Foxtrail image | 0.2.0 |
| Apache DevLake | v1.0.3-beta18 |
| OpenTelemetry Collector (contrib) | 0.166.0 |
| PostgreSQL (trial and smoke tests) | 16.16 |
| Caddy (trial, `https` profile) | 2.11.9 |

Upgrading: nothing to do; this is the first release. Foxtrail images older than the first release with `/livez` need `probes.livenessPath: /healthz` (EKS) or `liveness_path = "/healthz"` (ECS).
