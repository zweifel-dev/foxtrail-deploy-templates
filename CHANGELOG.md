# Changelog

One entry per release of this repository. The chart's `version` is the release number; the git tag is `v<version>`.

## Unreleased

- The chart's ingress works with any ingress controller. New values: `ingress.className` (empty uses the cluster's default class), `ingress.annotations` and `ingress.tlsSecretName` (the TLS Secret for `publicUrl`'s host). The AWS Load Balancer Controller annotations, `ingress.scheme` and `ingress.certificateArn` apply only with `className: alb`. Upgrading from 0.1.0 on EKS: set `ingress.className: alb`, as `examples/eks/values*.yaml` now do.
- The docs are rewritten for any Kubernetes cluster ([Install on Kubernetes](docs/kubernetes.md)), any container platform ([Run the containers](docs/containers.md)) and Docker Compose. They are shorter.
- The AWS guides moved next to their examples: `docs/eks.md` to [examples/eks/README.md](examples/eks/README.md) and `docs/ecs.md` to [terraform/ecs/README.md](terraform/ecs/README.md).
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
