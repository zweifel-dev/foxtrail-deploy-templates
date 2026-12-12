# Configuration reference

Every setting the templates pass to Foxtrail, DevLake and the Collector. When you [run the containers](containers.md) yourself, set them as environment variables.

In the Helm chart, plain settings are values and secret settings are keys in the Secret `secrets.name` (default `foxtrail`), each named exactly as the variable. Add other settings through `env` (plain) or `secretEnv` (read from the same Secret).

| Setting | Required | Chart value | Notes |
| --- | --- | --- | --- |
| `FOXTRAIL_PUBLIC_URL` | yes | `publicUrl` | The `https://` address people and MCP clients use. Also the OAuth issuer and the host Foxtrail accepts. No path. |
| `FOXTRAIL_DATABASE_URL` | yes | Secret | See [Database setup](database.md). |
| `FOXTRAIL_SESSION_SECRET` | yes | Secret | A long random value. Signs cookies and protects stored connection values. Changing it signs everyone out and means entering every connection again. Back it up. |
| `FOXTRAIL_LICENSE_KEY` | yes | Secret | Your license key. Or `FOXTRAIL_LICENSE_KEY_FILE`, the path of a file that holds it (the Compose trial uses that). Set exactly one. |
| `FOXTRAIL_GITHUB_APP_ID` | yes | `github.appId` | |
| `FOXTRAIL_GITHUB_APP_PRIVATE_KEY` | yes | Secret | The App's private key. Or `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`. Foxtrail refuses to start without exactly one of the two. |
| `FOXTRAIL_INITIAL_ADMIN_EMAIL` | first start | `initialAdmin.email` | Foxtrail refuses to start when no administrator exists and this is unset. Harmless to leave set. |
| `FOXTRAIL_INITIAL_ADMIN_PASSWORD` | first start, password sign-in | Secret (optional key) | One-time password, changed at first sign-in. You may remove it afterwards. |
| `FOXTRAIL_AUTH_MODE` | no | `auth.mode` | `password` (default) or `microsoft`. Microsoft sign-in is single sign-on, a Foxtrail Enterprise feature. |
| `FOXTRAIL_OIDC_ISSUER`, `FOXTRAIL_OIDC_CLIENT_ID` | with `microsoft` | `auth.oidc.issuer`, `auth.oidc.clientId` | Your Entra app registration. Its redirect URI is `<FOXTRAIL_PUBLIC_URL>/auth/callback`. |
| `FOXTRAIL_OIDC_CLIENT_SECRET` | with `microsoft` | Secret | |
| `FOXTRAIL_GITHUB_WEBHOOK_SECRET` | no | Secret (optional key) | Unset: webhook deliveries are acknowledged and dropped. |
| `FOXTRAIL_MODEL_API_KEY` | no | Secret (optional key) | For the drafting jobs (Enterprise knowledge layer). An administrator can also enter a key on **Integrations**. |
| `FOXTRAIL_MODEL_BASE_URL`, `FOXTRAIL_MODEL_ID` | no | `model.baseUrl`, `model.id` | Unset: Foxtrail's defaults (Anthropic's API, `claude-sonnet-5-5`). |
| `FOXTRAIL_ALTERNATE_HOST` | no | `alternateHost` | A second host name Foxtrail accepts. |
| `FOXTRAIL_DEVLAKE_URL` | yes, set by the chart | | DevLake's internal address. Chart: `http://<release>-devlake:8080`. Compose: `http://devlake:8080`. |
| `FOXTRAIL_ZOEKT_URL` | yes, set by the chart | | zoekt's address: `http://127.0.0.1:6070` (Compose: `http://zoekt:6070`). |
| `FOXTRAIL_DATA_DIR`, `FOXTRAIL_PORT`, `CTAGS_COMMAND` | set by the image | | `/data`, `8000`, `/usr/bin/universal-ctags`. The templates repeat them so you can see them. |
| `FOXTRAIL_SCHEDULER_ENABLED` | set by the chart | | `true`: the one copy runs the timers. |
| `FOXTRAIL_DEVLAKE_SCHEMA` | no | `devlake.schema` | `devlake`. |
| `FOXTRAIL_DELIVERY_COLLECT_CRON`, `FOXTRAIL_DELIVERY_SYNC_MINUTES` | no | `delivery.collectCron`, `delivery.syncMinutes` | When DevLake collects (cron, UTC; default `0 */6 * * *`) and how often Foxtrail copies its data (default 60 minutes). |
| `FOXTRAIL_USAGE_RETENTION_DAYS`, `FOXTRAIL_PRODUCTS_ENABLED`, `FOXTRAIL_AI_ATTRIBUTION_ENABLED` | no | `usageRetentionDays`, `productsEnabled`, `aiAttributionEnabled` | Unset: Foxtrail's defaults. |
| `HTTPS_PROXY`, `NO_PROXY` | no | `env` | For a network that requires a proxy. |
| Any other `FOXTRAIL_*` delivery, metrics, flow, investment, quality, AI or story setting | no | `env` | Each organization can change these on **Settings**; the environment only sets the starting value. Foxtrail's own docs list them: [Environment variables](https://foxtrail.tech/docs/administration/deployment#environment-variables), also at `<your public URL>/docs` in your installation. |

Not passed:

- `FOXTRAIL_ENTERPRISE`: no longer read. The license key carries the edition.
- `FOXTRAIL_DIRECTORY_DATABASE_URL`, `FOXTRAIL_DATABASE_SERVERS`, `FOXTRAIL_CODE_NODES`, `FOXTRAIL_ORG_POOL_MAX`, `FOXTRAIL_GITHUB_APP_CLIENT_ID`, `FOXTRAIL_GITHUB_APP_CLIENT_SECRET`: several organizations only. With one organization every installation of the App is used.
- `FOXTRAIL_DEV_ADMIN`: localhost development only.
- `FOXTRAIL_DEVLAKE_WEBHOOK_KEY`: used only by Foxtrail's synthetic data loader. The delivery webhook key is kept in Foxtrail's database.
- `FOXTRAIL_ZOEKT_GIT_INDEX`, `FOXTRAIL_CHANGELOG_DIR`: set by the image.
- `FOXTRAIL_DEVLAKE_DATABASE_URL`: only for a DevLake in another database. Add it through `secretEnv`.

## DevLake

| Setting | Where | Notes |
| --- | --- | --- |
| `DB_URL` | Secret `foxtrail-devlake` (`devlake.secretName`) | `postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake` |
| `ENCRYPTION_SECRET` | the same | Encrypts the tool tokens DevLake stores. Set it once, back it up, never change it. Generate one with `openssl rand -base64 2000 \| tr -dc 'A-Z' \| fold -w 128 \| head -n 1`. |
| `PLUGIN_DIR`, `REMOTE_PLUGIN_DIR`, `MODE`, `LOGGING_DIR`, `TZ` | set by the chart | `bin/plugins`, `python/plugins`, `release`, `/app/logs`, `UTC` |

The image is `apache/devlake:v1.0.3-beta18` (`devlake.image`). You never open DevLake's own screens: Foxtrail sets DevLake up through its API when an administrator adds delivery tools on **Integrations**.

## Collector

| Setting | Where | Notes |
| --- | --- | --- |
| `collector.enabled`, `collector.config` | chart values | Off by default. `config` is `foxtrail`, `datadog` or `newrelic`. |
| `FOXTRAIL_OTEL_TOKEN` | Secret `foxtrail-collector` (`collector.secretName`) | An ingestion token from Foxtrail. |
| `DD_API_KEY` | the same | With `datadog`. |
| `NEW_RELIC_LICENSE_KEY` | the same | With `newrelic`. |
| `DD_SITE`, `NEW_RELIC_OTLP_ENDPOINT` | `collector.env` | Default `datadoghq.com` and `https://otlp.nr-data.net` (EU accounts: `https://otlp.eu01.nr-data.net`). |
| `FOXTRAIL_PUBLIC_URL` | set by the chart | The Collector sends to Foxtrail's public address. |
