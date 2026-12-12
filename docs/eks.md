# Install on Amazon EKS

Installs Foxtrail with the Helm chart in `charts/foxtrail`. Read [Prerequisites](prerequisites.md) first: you need an EKS cluster, PostgreSQL 16, a certificate, a GitHub App and a [license key](license-key.md).

Needs an AWS account and an EKS cluster. Run the commands from the root of this repository.

1. Create the database and roles: [Database setup](database.md).
2. If the cluster has no gp3 StorageClass, add one: `kubectl apply -f examples/eks/storageclass-gp3.yaml`.
3. Create the namespace and the Secrets `foxtrail` and `foxtrail-devlake`, as [examples/eks/secrets.md](../examples/eks/secrets.md) shows.
4. Copy `examples/eks/values.yaml` to `my-values.yaml` and change `publicUrl`, `github.appId`, `initialAdmin.email` and `ingress.certificateArn`. For Microsoft sign-in start from `values-microsoft-sign-in.yaml`; for the Collector, from `values-collector.yaml`.
5. Install:

   ```sh
   helm install foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml
   ```

   The notes it prints say how to follow the first start. The first start migrates the database before Foxtrail serves; the startup probe allows 15 minutes.
6. When the load balancer exists (`kubectl get ingress -n foxtrail foxtrail`), point a DNS record for your host name at its address.
7. Open your address and sign in as the initial administrator with the one-time password, then set a new one. Add repositories on Code > Repositories.

Helm 3 and Helm 4 both work. To check your values before installing: `helm template foxtrail ./charts/foxtrail -f my-values.yaml`.

Next, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations), [give people access](https://foxtrail.tech/docs/administration/users-and-roles), and have each engineer [set up their AI tool](https://foxtrail.tech/docs/get-started/connect-claude-code).

Then [send agent telemetry](agent-telemetry.md) if you want it, and read [Upgrades, health checks and backups](operations.md) before your first upgrade. Every setting is in the [Configuration reference](configuration.md); problems are in [Troubleshooting](troubleshooting.md).
