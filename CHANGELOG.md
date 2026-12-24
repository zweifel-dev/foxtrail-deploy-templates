# Changelog

One entry per release of this repository. The chart's `version` is the release number; the git tag is `v<version>`.

## 1.1.1

Tagged `v1.1.1`. Runs Foxtrail 1.1.1.

- Every template, the chart and the Compose trial now start Foxtrail 1.1.1 unless you set another version. Nothing else in the templates changed.

Upgrading from 1.1.0: change the version or the `ref` in your template. Foxtrail 1.1.1 makes no database changes, and no template setting changes. [Foxtrail's changelog](https://foxtrail.tech/changelog) says what changes in the app.

Tested with: Foxtrail image 1.1.1, Apache DevLake v1.0.3-beta18, OpenTelemetry Collector (contrib) 0.166.0, PostgreSQL 16.16, Caddy 2.11.9.

## 1.1.0

Tagged `v1.1.0`. Runs Foxtrail 1.1.0, and takes the same number as the Foxtrail image. There was no 1.0.0 release.

- Every template, the chart and the Compose trial now start Foxtrail 1.1.0 unless you set another version.
- The [Configuration reference](docs/configuration.md) lists only the settings you fill in and the optional ones, and says where each template keeps the secrets it generates. The docs call the parts Foxtrail, its code search and its delivery collector, and say each thing once. No value, variable or resource name changed.

Upgrading from 0.2.0: take a database snapshot first, because Foxtrail 1.1.0 changes the database when it starts and the changes can't be undone. Then change the version or the `ref` in your template. No template setting changes. [Foxtrail's changelog](https://foxtrail.tech/changelog) says what changes in the app.

Tested with: Foxtrail image 1.1.0, Apache DevLake v1.0.3-beta18, OpenTelemetry Collector (contrib) 0.166.0, PostgreSQL 16.16, Caddy 2.11.9.

## 0.2.0

Tagged `v0.2.0`. The template catalog: generic, AWS, Google Cloud and Azure templates in three sizes.

- **A catalog of templates.** The README opens with a "Pick a template" table. New templates: [generic/kubernetes](generic/kubernetes/) (any cluster; `setup.sh` creates the Secrets and can run PostgreSQL in the cluster) and [generic/docker-vm](generic/docker-vm/) (one Linux machine; `install.sh` installs Docker, generates every secret, puts Caddy in front and dumps the database nightly).
- **Sizes.** The chart's new `size` value (`small`, `medium`, `large`) sets the requests, limits and `/data` size; see [SIZES.md](SIZES.md). `small` equals 0.1.0's defaults. `resources`, `devlake.resources` and `persistence.size` now default to empty and override the size part by part. Upgrading: values files that set them keep working.
- **AWS templates.** [aws/ecs-fargate](aws/ecs-fargate/) and [aws/ecs-ec2](aws/ecs-ec2/) create the network (optional), RDS for PostgreSQL 16, the certificate and every secret; you put only the license key and GitHub App key (`put_secrets` output). [aws/eks](aws/eks/) (was `examples/eks`) adds Terraform for RDS and the ACM certificate, and its `values.yaml` uses `ingress.preset: aws-alb` and `databaseInit.enabled: true`. [aws/ec2-vm](aws/ec2-vm/) runs Foxtrail on one EC2 VM (small, medium) that installs itself once the two secrets are in Secrets Manager, with daily snapshots, Session Manager instead of SSH and optionally RDS.
- **Azure templates.** [azure/aks](azure/aks/) (PostgreSQL 16 Flexible Server and a Key Vault certificate for the application routing add-on), [azure/container-apps](azure/container-apps/) (Foxtrail, search and DevLake on a Dedicated workload profile, `/data` on an NFS file share, secrets in Key Vault) and [azure/vm](azure/vm/) (one VM that fetches its two secrets from Key Vault and runs `generic/docker-vm/install.sh`, with a daily backup). They share [modules/azure-postgres](modules/azure-postgres/).
- **Google Cloud templates.** [gcp/gke](gcp/gke/) creates Cloud SQL for PostgreSQL 16 (private IP, backups with point-in-time recovery), a static IP and Secret Manager secrets for an existing GKE cluster, with Helm values for the `gke` ingress preset. [gcp/compute-engine-vm](gcp/compute-engine-vm/) creates one VM that installs itself with `generic/docker-vm/install.sh` once the license key and GitHub App key are in Secret Manager, with daily disk snapshots and optional Cloud SQL. [gcp/cloud-run.md](gcp/cloud-run.md) explains why there is no Cloud Run template.
- **`terraform/ecs` moved to [modules/aws-ecs](modules/aws-ecs/)** and gained `size`, `capacity = "ec2"`, `provided_secret_arn` and `database_init`; `terraform/examples/ecs` is removed. Upgrading: change the module source to `//modules/aws-ecs`; existing inputs keep their meaning and defaults.
- **Database set-up without a separate step.** The chart's `databaseInit.enabled` runs `database/create.sql` in an init container with the administrator's URL from the Secret. `generic/kubernetes/setup.sh --database-host` and `generic/docker-vm/install.sh --database-host` need only the server and its administrator; they generate the role passwords.
- **Ingress presets.** `ingress.preset` writes the settings for a cloud's own controller: `aws-alb` (also chosen by `className: alb`), `gke` (GKE Ingress with a Google-managed certificate, an HTTPS redirect and container-native load balancing) and `azure-app-routing` (AKS application routing with a Key Vault certificate).
- The chart's ingress works with any ingress controller. New values: `ingress.className` (empty uses the cluster's default class), `ingress.annotations` and `ingress.tlsSecretName` (the TLS Secret for `publicUrl`'s host). The AWS Load Balancer Controller annotations, `ingress.scheme` and `ingress.certificateArn` apply only with `className: alb`. Upgrading from 0.1.0 on EKS: set `ingress.className: alb`, as `aws/eks/values*.yaml` now do.
- The docs are rewritten for any Kubernetes cluster ([Install on Kubernetes](docs/kubernetes.md)), any container platform ([Run the containers](docs/containers.md)) and Docker Compose. They are shorter.
- The AWS guides moved next to their examples: `docs/eks.md` to [aws/eks/README.md](aws/eks/README.md) and `docs/ecs.md` to [aws/ecs-fargate/README.md](aws/ecs-fargate/README.md).
- The README is now a short overview with a "pick your path" table, and the guides are in `docs/`, one page each.
- License keys: every installation starts with a 30-day trial, and plans are priced per seat. See [Getting a license key](docs/license-key.md).
- Agent telemetry starts with the Foxtrail SDK, the simplest way to send it from agent frameworks.

Tested with: Foxtrail image 0.2.0, Apache DevLake v1.0.3-beta18, OpenTelemetry Collector (contrib) 0.166.0, PostgreSQL 16.16, Caddy 2.11.9.

Upgrading from 0.1.0: on EKS set `ingress.className: alb` (or `ingress.preset: aws-alb`); with the ECS module, change its source to `//modules/aws-ecs?ref=v0.2.0`. Everything else keeps its meaning and defaults.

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
