# Configuration reference

The settings you give Foxtrail. Where they go:

- **Helm chart:** plain settings are the values in the Chart column. Secret settings are keys of the Secret `foxtrail`, named exactly as the setting. Anything else goes in `env` (plain) or `secretEnv` (read from the same Secret).
- **Compose and the one-machine templates:** `.env` (`/opt/foxtrail/compose/.env` on a VM). Compose passes the sign-in, webhook, model, alternate host and delivery schedule settings.
- **Terraform templates:** `terraform.tfvars` takes the required ones. The ECS module and Azure Container Apps take other plain settings in `environment`.
- **Your own containers:** environment variables.

## Required

| Setting | Chart | What to put |
| --- | --- | --- |
| `FOXTRAIL_PUBLIC_URL` | `publicUrl` | The `https://` address people and MCP clients use, such as `https://foxtrail.acme.example.com`. No path. Foxtrail accepts only this host name. |
| `FOXTRAIL_DATABASE_URL` | Secret | The `foxtrail` role's connection URL ([Database setup](database.md)). |
| `FOXTRAIL_SESSION_SECRET` | Secret | A long random value, such as `openssl rand -base64 48`. |
| `FOXTRAIL_LICENSE_KEY` | Secret | Your license key ([Getting a license key](license-key.md)). Or `FOXTRAIL_LICENSE_KEY_FILE`, the path of a file that holds it. |
| `FOXTRAIL_GITHUB_APP_ID` | `github.appId` | Your [GitHub App](prerequisites.md#github-app)'s id. |
| `FOXTRAIL_GITHUB_APP_PRIVATE_KEY` | Secret | The App's private key, the whole `.pem` file. Or `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`. |
| `FOXTRAIL_INITIAL_ADMIN_EMAIL` | `initialAdmin.email` | The first administrator. Needed at the first start; harmless to leave set. |
| `FOXTRAIL_INITIAL_ADMIN_PASSWORD` | Secret | Their one-time password, changed at first sign-in. Not needed with Microsoft sign-in. You may remove it afterwards. |

## Optional

| Setting | Chart | What it does |
| --- | --- | --- |
| `FOXTRAIL_AUTH_MODE=microsoft`, `FOXTRAIL_OIDC_ISSUER`, `FOXTRAIL_OIDC_CLIENT_ID`, `FOXTRAIL_OIDC_CLIENT_SECRET` (secret) | `auth.mode`, `auth.oidc.issuer`, `auth.oidc.clientId`, Secret | Sign-in with Microsoft Entra ID instead of passwords (Enterprise). The app registration's redirect URI is `<FOXTRAIL_PUBLIC_URL>/auth/callback`. |
| `FOXTRAIL_GITHUB_WEBHOOK_SECRET` | Secret | The GitHub App's webhook secret. Without it, Foxtrail drops webhook deliveries and repositories refresh on the schedule. |
| `FOXTRAIL_MODEL_API_KEY` | Secret | A model key for the drafting jobs (Enterprise). An administrator can also enter one on **Integrations**. |
| `FOXTRAIL_MODEL_BASE_URL` | `model.baseUrl` | Foxtrail calls models through the Anthropic Messages API. Leave empty for Anthropic's, or give any gateway that serves that API, such as a LiteLLM proxy (in front of OpenAI, Azure OpenAI, Amazon Bedrock, Google Vertex AI and others), OpenRouter or a local Ollama; not OpenAI's or Bedrock's own endpoints. See [Integrations](https://docs.foxtrail.tech/administration/integrations). |
| `FOXTRAIL_MODEL_ID` | `model.id` | The model to use, one the endpoint knows. Empty: `claude-sonnet-5-5`. |
| `FOXTRAIL_ALTERNATE_HOST` | `alternateHost` | A second host name Foxtrail accepts. |
| `HTTPS_PROXY`, `NO_PROXY` | `env` | For a network that requires a proxy. |
| `FOXTRAIL_DELIVERY_COLLECT_CRON` | `delivery.collectCron` | When Foxtrail collects from your delivery tools (Jira, Jenkins, PagerDuty and others): cron, UTC. Empty: every 6 hours. |
| `FOXTRAIL_USAGE_RETENTION_DAYS`, `FOXTRAIL_PRODUCTS_ENABLED`, `FOXTRAIL_AI_ATTRIBUTION_ENABLED` | `usageRetentionDays`, `productsEnabled`, `aiAttributionEnabled` | Usage retention in days, and whether the products and AI attribution features start on. Empty: Foxtrail's defaults. |
| Agent telemetry Collector | `collector.enabled`, `collector.config` | Sends your agents' telemetry to Foxtrail, and to Datadog or New Relic: [Collector](#collector). |

Each organization changes its other settings on **Settings** in Foxtrail. To give one a starting value, see [Environment variables](https://docs.foxtrail.tech/administration/deployment#environment-variables) and pass it through `env`.

The templates set Foxtrail's internal wiring themselves (the addresses of its code search and delivery collector, ports, paths, the scheduler): leave those as the templates set them.

## Generated for you

The templates generate the session secret, the database passwords, the one-time administrator password and the delivery collector's encryption secret, which protects the tool tokens it stores. You need to keep two of them:

| Template | Session secret | Delivery collector's encryption secret |
| --- | --- | --- |
| generic/kubernetes, aws/eks, gcp/gke, azure/aks (`setup.sh`) | Secret `foxtrail`, key `FOXTRAIL_SESSION_SECRET` | Secret `foxtrail-devlake`, key `ENCRYPTION_SECRET` |
| generic/docker-vm and the VM templates | `/opt/foxtrail/compose/.env`, `FOXTRAIL_SESSION_SECRET` (gcp/compute-engine-vm: also the secret `foxtrail-settings`) | the same file, `DEVLAKE_ENCRYPTION_SECRET` |
| aws/ecs-fargate, aws/ecs-ec2 | Secrets Manager `<name>/generated`, key `FOXTRAIL_SESSION_SECRET`, and the Terraform state | the same secret, key `ENCRYPTION_SECRET` |
| azure/container-apps | Key Vault `foxtrail-session-secret`, and the Terraform state | Key Vault `devlake-encryption-secret` |
| Compose trial | `compose/.env`, which you fill in | the same file |

Back both up and never change them. With new values, Foxtrail can't read the connections and tool tokens it stored, and each one must be entered again on **Integrations**.

To make the encryption secret by hand (128 capital letters): `openssl rand -base64 2000 | tr -dc 'A-Z' | fold -w 128 | head -n 1`.

## Collector

The optional OpenTelemetry Collector ([Agent telemetry](agent-telemetry.md)) reads its secrets from the Secret `foxtrail-collector` (`collector.secretName`):

| Setting | Notes |
| --- | --- |
| `FOXTRAIL_OTEL_TOKEN` | An ingestion token from **Integrations > Agent telemetry**. |
| `DD_API_KEY` | With `collector.config: datadog`. |
| `NEW_RELIC_LICENSE_KEY` | With `collector.config: newrelic`. |
| `DD_SITE`, `NEW_RELIC_OTLP_ENDPOINT` | Plain, in `collector.env`. Default `datadoghq.com` and `https://otlp.nr-data.net` (EU accounts: `https://otlp.eu01.nr-data.net`). |

Outside the chart, also set `FOXTRAIL_PUBLIC_URL`: the Collector sends to Foxtrail's public address.
