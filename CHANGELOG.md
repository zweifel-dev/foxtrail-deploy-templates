# Changelog

One entry per release of this repository. The chart's `version` is the release number; the git tag is `v<version>`.

## 0.1.0

Not tagged yet. The Foxtrail version below is a placeholder until the first image with the license key and `/livez` is published.

First release: a Helm chart for EKS, a Terraform module for ECS on Fargate, a Docker Compose trial, the database script and three OpenTelemetry Collector configurations.

Tested with:

| Component | Version |
|---|---|
| Foxtrail image | 0.2.0 (placeholder for the first release with the license key and `/livez`) |
| Apache DevLake | v1.0.3-beta18 |
| OpenTelemetry Collector (contrib) | 0.166.0 |
| PostgreSQL (trial and smoke tests) | 16.16 |
| Caddy (trial, `https` profile) | 2.11.9 |

Upgrading: nothing to do; this is the first release. Foxtrail images older than the first release with `/livez` need `probes.livenessPath: /healthz` (EKS) or `liveness_path = "/healthz"` (ECS).
