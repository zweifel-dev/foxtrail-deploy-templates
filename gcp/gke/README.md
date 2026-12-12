# Foxtrail on Google Kubernetes Engine

The Helm chart on a GKE cluster you already have, with Cloud SQL for PostgreSQL 16 and a static IP made by Terraform. Pick it when you run GKE, or want Foxtrail on Google Cloud without looking after a machine: on GKE Autopilot, Google runs the nodes and you pay for what the pods ask for.

| You need | |
| --- | --- |
| A GKE cluster, Autopilot or Standard | Kubernetes 1.30 or later, VPC-native (the default). Autopilot is the simpler choice if you don't want to manage nodes. On Standard, amd64 nodes with room for your [size](../../SIZES.md) and the HTTP load balancing add-on on (the default) |
| Private services access on the cluster's VPC | so Cloud SQL gets a private IP there. Check with `gcloud services vpc-peerings list --network <name>`; if it lists nothing, set `create_private_service_access = true` |
| Permissions in the project | to create Cloud SQL instances, addresses and secrets (for example Owner, or Editor with Secret Manager Admin) |
| Terraform 1.9 or later, gcloud, kubectl, Helm 3 or 4, openssl | on your machine, with `gcloud auth application-default login` done and kubectl pointed at the cluster |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |
| A DNS name | for Foxtrail, such as `foxtrail.acme.example.com` |

## What it creates per size

Terraform creates the Cloud SQL instance (PostgreSQL 16, Enterprise edition, private IP only, TLS required, SSD that grows by itself, daily backups kept 7 days with point-in-time recovery), its `postgres` administrator with a generated password, a static IP for the Ingress, and two empty Secret Manager secrets, `foxtrail-license-key` and `foxtrail-github-app-key`. The chart then creates the pods, a `/data` disk and the load balancer with a Google-managed certificate.

| Size | Cloud SQL | `/data` (standard-rwo) | Pods ask for | Approximate monthly cost |
| --- | --- | --- | --- | --- |
| `small` | `db-custom-2-4096` (2 vCPU, 4 GiB), one zone, 50 GB | 100 GiB | 1.75 vCPU, 6 GiB | $196 |
| `medium` | `db-custom-2-8192` (2 vCPU, 8 GiB), standby in a second zone, 100 GB | 250 GiB | 5 vCPU, 20 GiB | $514 |
| `large` | `db-custom-4-16384` (4 vCPU, 16 GiB), standby in a second zone, 200 GB | 500 GiB | 10 vCPU, 40 GiB | $1,010 |

The cost is approximate: us-central1 list prices, December 2026, 730 hours a month, without discounts. It adds Cloud SQL ([Cloud SQL pricing](https://cloud.google.com/sql/pricing): small $89, medium $236, large $473), the `/data` balanced persistent disk at $0.10 per GiB ([Disk pricing](https://cloud.google.com/compute/disks-image-pricing)), the load balancer's forwarding rules at $18 ([Network pricing](https://cloud.google.com/vpc/network-pricing); the static IP is free while the load balancer uses it) and the pods' requests on Autopilot at $0.0445 per vCPU-hour and $0.0049225 per GiB-hour ([GKE pricing](https://cloud.google.com/kubernetes-engine/pricing)). Not included: Cloud SQL backup storage ($0.08 per GiB a month), data processed by the load balancer, network egress, and the cluster's own fee ($0.10 an hour, which GKE's monthly free credit covers for one cluster per billing account). On a Standard cluster you pay for nodes instead of pod requests.

## 1. Fill in `terraform.tfvars`

```sh
cp terraform.tfvars.example terraform.tfvars
```

Set `project_id`, `region` (the cluster's), `size`, `network` (the cluster's VPC) and `create_private_service_access`. Every other input is described in `variables.tf`; each number that `size` sets can be overridden on its own, such as `database_disk_size_gb`.

Terraform state holds the database administrator's password. Keep it in a protected remote backend, such as a Cloud Storage bucket with versioning and access limited to the people who run Terraform.

## 2. Apply

```sh
terraform init
terraform apply
```

Cloud SQL takes about ten minutes to create.

## 3. Put your two secrets in Secret Manager

With `license.key` and `github-app.pem` in this folder (the commands are also in `terraform output put_secrets`):

```sh
gcloud secrets versions add foxtrail-license-key --project acme-prod --data-file license.key
gcloud secrets versions add foxtrail-github-app-key --project acme-prod --data-file github-app.pem
```

Secret Manager is where the two values are kept. The chart reads one Kubernetes Secret, which `setup.sh` makes, so step 4 copies them from Secret Manager into it. To change one later, add a new version and run step 4 again.

## 4. Create the Kubernetes Secrets and install

Fill in `values.yaml` (`size`, `publicUrl`, `github.appId`, `initialAdmin.email`; `ingress.gke.staticIpName` is `terraform output static_ip_name`). Then run the commands that `terraform output -raw next_steps` prints, from this folder. They are:

```sh
gcloud secrets versions access latest --secret foxtrail-license-key --project acme-prod --out-file license.key
gcloud secrets versions access latest --secret foxtrail-github-app-key --project acme-prod --out-file github-app.pem

DATABASE_ADMIN_PASSWORD="$(terraform output -raw database_admin_password)" ../../generic/kubernetes/setup.sh \
  --license-key license.key --github-app-key github-app.pem \
  --database-host 10.30.0.3 --database-admin-user postgres
rm license.key github-app.pem

helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml
```

`setup.sh` generates the database role passwords, the session secret, DevLake's encryption secret and a one-time administrator password, and prints the password. It keeps them in the Kubernetes Secrets `foxtrail` and `foxtrail-devlake`; back those two up. With `databaseInit.enabled: true`, Foxtrail creates its database and roles on Cloud SQL before it starts. The first start migrates the database, which can take up to 15 minutes. More on `setup.sh`: [generic/kubernetes](../../generic/kubernetes/README.md).

## 5. Point DNS and sign in

Add an A record for your host at the static IP (`terraform output static_ip_address`). The Google-managed certificate turns Active once the record resolves, which can take up to an hour; until then HTTPS fails.

```sh
kubectl rollout status -n foxtrail deploy/foxtrail --timeout=15m
kubectl get managedcertificate -n foxtrail
```

Open your address and sign in as the initial administrator with the password `setup.sh` printed. Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations) and [give people access](https://docs.foxtrail.tech/administration/users-and-roles).

## An internal load balancer

To keep Foxtrail inside your network, set `internal = true` and `subnetwork` (the cluster's subnet) in `terraform.tfvars`, and in `values.yaml` set `ingress.scheme: internal`. Terraform then reserves a regional internal address instead of a global one. You also need:

- A proxy-only subnet in the region and a firewall rule from it to the pods: [Ingress for internal Application Load Balancers](https://cloud.google.com/kubernetes-engine/docs/how-to/internal-load-balance-ingress).
- Your own certificate, because Google-managed certificates are for internet-facing load balancers: put it in a TLS Secret in the `foxtrail` namespace and set `ingress.tlsSecretName`.

GitHub cannot deliver webhooks to an internal address; repositories refresh on the schedule instead.

## Change size later

Set `size` in both `terraform.tfvars` and `values.yaml`, then run `terraform apply` and `helm upgrade foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml`. Changing the Cloud SQL tier restarts the database (a few minutes of downtime), and Foxtrail restarts once. `standard-rwo` allows volume expansion, so a larger `/data` grows in place. The Cloud SQL disk never shrinks.

## Upgrade

Take a Cloud SQL backup first (`gcloud sql backups create --instance <terraform output database_instance>`). Then check out the newer release tag of this repository and run `helm upgrade` with the same command as above. Details: [Upgrades, health checks and backups](../../docs/operations.md).

## Delete

```sh
helm uninstall foxtrail -n foxtrail
```

The `/data` volume is kept on uninstall; delete it with `kubectl delete pvc -n foxtrail foxtrail`.

The Cloud SQL instance has deletion protection on, both in Terraform and in Google Cloud. To delete everything Terraform made, set `deletion_protection = false` in `terraform.tfvars`, run `terraform apply`, then `terraform destroy`. Cloud SQL takes a final backup as it deletes the instance and keeps it 30 days; restoring it is in [Manage backups of a deleted instance](https://cloud.google.com/sql/docs/postgres/backup-recovery/manage-backups-deleted-instance). The two secrets are deleted with their values. With `create_private_service_access`, Terraform also removes the connection and its range; `terraform destroy` can stop there while Google still releases Cloud SQL's side of it, so run it again later. The APIs Terraform turned on stay on.

More: [Install on Kubernetes](../../docs/kubernetes.md), [Database setup](../../docs/database.md), [Troubleshooting](../../docs/troubleshooting.md).
