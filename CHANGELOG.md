# Changelog

One entry per release of this repository. The chart's `version` is the release number; the git tag is `v<version>`.

## Unreleased

Documentation only; the templates are unchanged.

- The README is now a short overview with a "pick your path" table. The guides moved to `docs/`, one page each: what runs (now with sizing), prerequisites, EKS, ECS, the Compose trial, configuration, database setup, agent telemetry, operations, troubleshooting and license keys.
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
