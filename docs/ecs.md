# Install on Amazon ECS

Installs Foxtrail on ECS on Fargate with the Terraform module in `terraform/ecs`. Read [Prerequisites](prerequisites.md) first: you need a VPC, PostgreSQL 16, a certificate, a GitHub App and a [license key](license-key.md).

Needs an AWS account. Uses Terraform 1.9 or later and the AWS provider 6.

1. Create the database and roles: [Database setup](database.md).
2. Store Foxtrail's secret settings in AWS Secrets Manager as one JSON secret whose keys are the variable names. With `jq`, which keeps the line breaks of the App's key:

   ```sh
   jq -n \
     --arg db 'postgresql://foxtrail:<password>@<host>:5432/foxtrail?sslmode=require' \
     --arg session "$(openssl rand -base64 48)" \
     --arg license "$(cat license.key)" \
     --rawfile app github-app.pem \
     --arg admin '<one-time password>' \
     '{FOXTRAIL_DATABASE_URL: $db, FOXTRAIL_SESSION_SECRET: $session, FOXTRAIL_LICENSE_KEY: $license,
       FOXTRAIL_GITHUB_APP_PRIVATE_KEY: $app, FOXTRAIL_INITIAL_ADMIN_PASSWORD: $admin}' > foxtrail-secret.json
   aws secretsmanager create-secret --name acme/foxtrail --secret-string file://foxtrail-secret.json
   rm foxtrail-secret.json
   ```

   Do the same for DevLake (`acme/foxtrail-devlake` with keys `DB_URL` and `ENCRYPTION_SECRET`, see [examples/eks/secrets.md](../examples/eks/secrets.md) for the values) and, with the Collector, `acme/foxtrail-collector` (`FOXTRAIL_OTEL_TOKEN`, plus `DD_API_KEY` or `NEW_RELIC_LICENSE_KEY`).
3. Copy `terraform/examples/ecs/` to your own Terraform folder, change its module `source` to `git::https://github.com/zweifel-dev/foxtrail-deploy-templates.git//terraform/ecs?ref=v0.1.0`, copy `terraform.tfvars.example` to `terraform.tfvars` and fill it in.
4. Apply:

   ```sh
   terraform init
   terraform plan
   terraform apply
   ```

5. Point a DNS record for your host name at the `alb_dns_name` output (a Route 53 alias record uses `alb_zone_id` too).
6. Open your address and sign in as the initial administrator with the one-time password, then set a new one. Add repositories on Code > Repositories.

`secret_env_names` lists the keys your secret holds. ECS refuses to start a task whose secret lacks a key it names, so when you add an optional key (such as `FOXTRAIL_GITHUB_WEBHOOK_SECRET`) to the secret, add it to the list as well.

Next, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations), [give people access](https://foxtrail.tech/docs/administration/users-and-roles), and have each engineer [set up their AI tool](https://foxtrail.tech/docs/get-started/connect-claude-code).

Then [send agent telemetry](agent-telemetry.md) if you want it, and read [Upgrades, health checks and backups](operations.md) before your first upgrade. Every setting is in the [Configuration reference](configuration.md); problems are in [Troubleshooting](troubleshooting.md).
