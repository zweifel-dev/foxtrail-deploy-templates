# Troubleshooting

Start with the `foxtrail` container's log: `kubectl logs -n foxtrail deploy/foxtrail -c foxtrail` on EKS, the `/ecs/<name>/foxtrail` log group on ECS, `docker compose logs app` in the trial.

**A list of configuration errors at start.** Foxtrail checks every setting at once and stops with `Invalid Foxtrail configuration:` followed by one line per problem. Fix them all and start again. On ECS, a task that stops with `ResourceInitializationError` and a secrets message means the secret lacks a key that `secret_env_names` names.

**A failed migration.** The container stops before serving and the log ends with Liquibase's error. On EKS the pod restarts; on ECS the deployment fails and the previous task keeps running. Check that `FOXTRAIL_DATABASE_URL` reaches the database and that `foxtrail` owns database `foxtrail` ([Database setup](database.md)). If you need to roll back, follow [Upgrading and rolling back](operations.md#upgrading-and-rolling-back).

**"Bad Host header."** (400) The host name in the browser is not the one in `FOXTRAIL_PUBLIC_URL`. Use the public address, set `FOXTRAIL_ALTERNATE_HOST` for one second name, and make sure nothing in front of Foxtrail rewrites the `Host` header.

**`/healthz` answers 503 with `"check": "database"`.** Foxtrail cannot reach PostgreSQL: check the database's security group (the ECS module can add the rule with `database_security_group_id`), the password in the URL, and that the database accepts TLS.

**`/healthz` answers 503 with `"check": "zoekt"`.** The zoekt container is not running or not answering yet; see its log (`-c zoekt` on EKS, stream prefix `zoekt` on ECS). zoekt loads every index file at start, which takes a while on a large index.

**Liveness probe fails with 404 on `/livez`.** The image is older than the first release with `/livez`. Use the image tag this repository names, or set `probes.livenessPath: /healthz` (EKS) or `liveness_path = "/healthz"` (ECS) until you upgrade.

**Permission denied on `/data`.** Both containers run as uid and gid 1000 and need to own `/data`. On EKS the pod's `fsGroup: 1000` takes care of a new EBS volume; an existing claim (`persistence.existingClaim`) from elsewhere may need its files given to 1000:1000. On ECS the module's access point does it. In the trial, a bind mount you put in place of the named volume must be owned by 1000:1000.

**DevLake cannot reach the database.** DevLake's log shows connection or permission errors. Check `DB_URL`: `sslmode=require` for RDS, `search_path=devlake` present, the role `foxtrail_devlake` with its own password (URL-encoded if it is not hex), and the database security group admitting DevLake.

**The Test button for a delivery tool cannot reach DevLake.** Foxtrail reaches DevLake at `FOXTRAIL_DEVLAKE_URL`. Check that the DevLake pod or task is running and healthy; on EKS with `networkPolicy.enabled`, that the policy admits the Foxtrail pod; on ECS, that the VPC has DNS resolution and DNS host names on (Cloud Map needs them).

**DevLake's tool tokens cannot be read after `ENCRYPTION_SECRET` changed.** Put the old value back. If it is lost, enter each tool's token again on Integrations.

**Microsoft sign-in says the redirect URI does not match.** The Entra app registration's redirect URI must be exactly `<FOXTRAIL_PUBLIC_URL>/auth/callback`, with the same scheme and host name as the public address.

**GitHub webhooks do not arrive.** With an internal load balancer GitHub cannot reach Foxtrail; repositories refresh on the schedule instead. With an internet-facing one, check the App's Recent Deliveries: 401 "refused: the signature is not the App's" means `FOXTRAIL_GITHUB_WEBHOOK_SECRET` differs from the App's webhook secret; deliveries acknowledged with nothing happening mean the secret is unset.

**The license check-in fails.** Settings > License shows the last check-in and why it failed. Foxtrail needs outbound HTTPS to the check-in address inside the key, from the Foxtrail container; set `HTTPS_PROXY` if your network requires a proxy. A failed check-in changes nothing at once; Foxtrail retries and warns administrators well before it matters.

**The Collector logs errors from Foxtrail.**

- 401: the ingestion token is missing or wrong. Create a new one on Integrations > Agent telemetry and update `FOXTRAIL_OTEL_TOKEN`.
- 404: agent telemetry is switched off for the organization; switch it on on Integrations > Agent telemetry. A 404 for every path can also mean `FOXTRAIL_PUBLIC_URL` has a path or a trailing slash.
- 413: a request was over 5 MB after decompression. Lower `send_batch_max_size` of the `batch` processor.
- 415: the request was neither protobuf nor JSON. Keep `encoding: proto` on the `otlphttp/foxtrail` exporter.
