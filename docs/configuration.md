# Configuration reference

The chart and the ECS module pass Foxtrail the settings below and no others, unless you add them yourself: plain values through `env` (chart) or `environment` (ECS), secret ones through `secretEnv` (chart, read from the same Secret) or `secret_env_names` (ECS). Secret settings live in the Secret (`secrets.name`, default `foxtrail`) or the Secrets Manager secret (`secret_arn`), each under a key named exactly as the variable.

| Setting | Required | Chart value | ECS variable | Notes |
| --- | --- | --- | --- | --- |
| `FOXTRAIL_PUBLIC_URL` | yes | `publicUrl` | `public_url` | The `https://` address people and MCP clients use. Also the OAuth issuer and the host Foxtrail accepts. |
| `FOXTRAIL_DATABASE_URL` | yes | Secret | secret | See [Database setup](database.md). |
| `FOXTRAIL_SESSION_SECRET` | yes | Secret | secret | A long random value. Signs cookies and protects stored connection values. Changing it signs everyone out and means entering every connection again. Back it up. |
| `FOXTRAIL_LICENSE_KEY` | yes | Secret | secret | Your license key. Foxtrail also reads `FOXTRAIL_LICENSE_KEY_FILE` (the Compose trial uses that); set exactly one. |
| `FOXTRAIL_GITHUB_APP_ID` | yes | `github.appId` | `github_app_id` | |
| `FOXTRAIL_GITHUB_APP_PRIVATE_KEY` | yes | Secret | secret | The App's private key. Foxtrail refuses to start without exactly one of this and `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`. |
| `FOXTRAIL_INITIAL_ADMIN_EMAIL` | first start | `initialAdmin.email` | `initial_admin_email` | Foxtrail refuses to start when no administrator exists and this is unset. Harmless to leave set. |
| `FOXTRAIL_INITIAL_ADMIN_PASSWORD` | first start, password sign-in | Secret (optional key) | secret | One-time password, changed at first sign-in. May be removed afterwards. |
| `FOXTRAIL_AUTH_MODE` | no | `auth.mode` | `auth_mode` | `password` (default) or `microsoft`. Microsoft sign-in is single sign-on, a Foxtrail Enterprise feature. |
| `FOXTRAIL_OIDC_ISSUER`, `FOXTRAIL_OIDC_CLIENT_ID` | with `microsoft` | `auth.oidc.issuer`, `auth.oidc.clientId` | `oidc_issuer`, `oidc_client_id` | Your Entra app registration. Its redirect URI is `<FOXTRAIL_PUBLIC_URL>/auth/callback`. |
| `FOXTRAIL_OIDC_CLIENT_SECRET` | with `microsoft` | Secret | secret | |
| `FOXTRAIL_GITHUB_WEBHOOK_SECRET` | no | Secret (optional key) | secret | Unset, webhook deliveries are acknowledged and dropped. |
| `FOXTRAIL_MODEL_API_KEY` | no | Secret (optional key) | secret | For the drafting jobs (Enterprise knowledge layer). An administrator can also enter a key on Integrations. |
| `FOXTRAIL_MODEL_BASE_URL`, `FOXTRAIL_MODEL_ID` | no | `model.baseUrl`, `model.id` | `model_base_url`, `model_id` | Unset: Foxtrail's defaults (Anthropic's API, `claude-sonnet-5-5`). |
| `FOXTRAIL_ALTERNATE_HOST` | no | `alternateHost` | `alternate_host` | A second host name Foxtrail accepts. |
| `FOXTRAIL_DEVLAKE_URL` | set for you | | | EKS `http://<release>-devlake:8080`; ECS `http://devlake.<namespace>:8080`; Compose `http://devlake:8080`. |
| `FOXTRAIL_ZOEKT_URL` | set for you | | | `http://127.0.0.1:6070` (Compose: `http://zoekt:6070`). |
| `FOXTRAIL_DATA_DIR`, `FOXTRAIL_PORT`, `CTAGS_COMMAND` | set for you | | | `/data`, `8000`, `/usr/bin/universal-ctags`. The image sets the same values; the templates repeat them so you can see them. |
| `FOXTRAIL_SCHEDULER_ENABLED` | set for you | | | `true`: the one copy runs the timers. |
| `FOXTRAIL_DEVLAKE_SCHEMA` | no | `devlake.schema` | `devlake_schema` | `devlake`. |
| `FOXTRAIL_DELIVERY_COLLECT_CRON`, `FOXTRAIL_DELIVERY_SYNC_MINUTES` | no | `delivery.collectCron`, `delivery.syncMinutes` | `delivery_collect_cron`, `delivery_sync_minutes` | When DevLake collects (cron, UTC; default `0 */6 * * *`) and how often Foxtrail copies its data (default 60 minutes). |
| `FOXTRAIL_USAGE_RETENTION_DAYS`, `FOXTRAIL_PRODUCTS_ENABLED`, `FOXTRAIL_AI_ATTRIBUTION_ENABLED` | no | `usageRetentionDays`, `productsEnabled`, `aiAttributionEnabled` | `usage_retention_days`, `products_enabled`, `ai_attribution_enabled` | Unset: Foxtrail's defaults. |
| Any other `FOXTRAIL_*` delivery, metrics, flow, investment, quality, AI or story setting | no | `env` | `environment` | Each organization can change these on Settings; the environment only sets the starting value. Foxtrail's own docs list them: [Environment variables](https://foxtrail.tech/docs/administration/deployment#environment-variables), also at `<your public URL>/docs` in your installation. |

Not passed, and why:

- `FOXTRAIL_ENTERPRISE`: no longer read. The license key carries the edition.
- `FOXTRAIL_DIRECTORY_DATABASE_URL`, `FOXTRAIL_DATABASE_SERVERS`, `FOXTRAIL_CODE_NODES`, `FOXTRAIL_ORG_POOL_MAX`, `FOXTRAIL_GITHUB_APP_CLIENT_ID`, `FOXTRAIL_GITHUB_APP_CLIENT_SECRET`: several organizations only. With one organization every installation of the App is used.
- `FOXTRAIL_DEV_ADMIN`: localhost development only.
- `FOXTRAIL_DEVLAKE_WEBHOOK_KEY`: used only by Foxtrail's synthetic data loader. The delivery webhook key is kept in Foxtrail's database.
- `FOXTRAIL_ZOEKT_GIT_INDEX`, `FOXTRAIL_CHANGELOG_DIR`: set by the image.
- `FOXTRAIL_DEVLAKE_DATABASE_URL`: only for a DevLake in another database. Possible through `secretEnv` or `secret_env_names`.

## DevLake

| Setting | Where | Notes |
| --- | --- | --- |
| `DB_URL` | Secret `foxtrail-devlake` (`devlake.secretName`) or the secret `devlake_secret_arn` | `postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake` |
| `ENCRYPTION_SECRET` | the same | Encrypts the tool tokens DevLake stores. Set it once, back it up, never change it. |
| `PLUGIN_DIR`, `REMOTE_PLUGIN_DIR`, `MODE`, `LOGGING_DIR`, `TZ` | set for you | `bin/plugins`, `python/plugins`, `release`, `/app/logs`, `UTC` |

DevLake's image is `apache/devlake:v1.0.3-beta18` (`devlake.image` on EKS, `devlake_image` on ECS). You never open DevLake's own screens: Foxtrail sets DevLake up through its API when an administrator adds delivery tools on Integrations.

## Collector

| Setting | Where | Notes |
| --- | --- | --- |
| `collector.enabled`, `collector.config` | chart values | Off by default. `config` is `foxtrail`, `datadog` or `newrelic`. |
| `collector_enabled`, `collector_config` | ECS variables | The same. |
| `FOXTRAIL_OTEL_TOKEN` | Secret `foxtrail-collector` (`collector.secretName`) or `collector_secret_arn` | An ingestion token from Foxtrail. |
| `DD_API_KEY` | the same | With `datadog`. |
| `NEW_RELIC_LICENSE_KEY` | the same | With `newrelic`. |
| `DD_SITE`, `NEW_RELIC_OTLP_ENDPOINT` | `collector.env` or `collector_environment` | Default `datadoghq.com` and `https://otlp.nr-data.net` (EU accounts: `https://otlp.eu01.nr-data.net`). |
| `FOXTRAIL_PUBLIC_URL` | set for you | The Collector sends to Foxtrail's public address. |
