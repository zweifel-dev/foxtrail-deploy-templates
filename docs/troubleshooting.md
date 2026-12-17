# Troubleshooting

Start with the `foxtrail` container's log:

```sh
kubectl logs -n foxtrail deploy/foxtrail -c foxtrail   # Helm chart
docker compose logs app                                # Compose trial
```

## Foxtrail doesn't start

**`Invalid Foxtrail configuration:` and a list.** One line per problem. Fix them all and start again ([Configuration reference](configuration.md)).

**A failed migration.** The log ends with Liquibase's error. Check that `FOXTRAIL_DATABASE_URL` reaches the database and that `foxtrail` owns database `foxtrail` ([Database setup](database.md)). To go back, see [Roll back](operations.md#roll-back).

**Liveness probe gets 404 on `/livez`.** The image predates `/livez`. Use the tag this repository names, or set `probes.livenessPath: /healthz`.

**Permission denied on `/data`.** `/data` must be owned by uid and gid 1000. The chart's `fsGroup` handles a new volume; an existing claim or a bind mount may need `chown -R 1000:1000`.

## Health checks fail

**`/healthz` answers 503 with `"check": "database"`.** Check the database's firewall rules, the password in the URL, and that the database accepts TLS.

**`/healthz` answers 503 with `"check": "zoekt"`.** Code search isn't running or is still loading the index, which takes a while when it's large. See its log: `kubectl logs -n foxtrail deploy/foxtrail -c zoekt` or `docker compose logs zoekt`.

**"Bad Host header" (400).** The host name isn't the one in `FOXTRAIL_PUBLIC_URL`. Use the public address, set `FOXTRAIL_ALTERNATE_HOST` for a second name, and check that nothing in front rewrites `Host`.

## Delivery tools

**A delivery tool's Test button fails to connect.** Check that the delivery collector is running and healthy (`kubectl get pods -n foxtrail` or `docker compose ps`), and with `networkPolicy.enabled` that the policy admits the Foxtrail pod.

**The delivery collector can't reach the database.** Check its `DB_URL` ([Database setup](database.md#connection-urls)): `sslmode=require`, the role's own password (URL-encoded if not hex), and firewall rules.

**Tool tokens can't be read after the encryption secret changed.** Put the old value back ([where it is](configuration.md#generated-for-you)), or enter each token again on **Integrations**.

## Sign-in and GitHub

**Microsoft sign-in: redirect URI doesn't match.** The Entra app's redirect URI must be exactly `<FOXTRAIL_PUBLIC_URL>/auth/callback`.

**GitHub webhooks don't arrive.** If GitHub can't reach Foxtrail, repositories refresh on the schedule. Otherwise check the App's **Recent Deliveries**:

- 401 "refused: the signature is not the App's": `FOXTRAIL_GITHUB_WEBHOOK_SECRET` differs from the App's webhook secret.
- Acknowledged with nothing happening: the secret is unset.

## License check-in

**The check-in fails.** **Settings > License** shows why. Foxtrail needs outbound HTTPS to the address inside the key; set `HTTPS_PROXY` if you use a proxy. One failure changes nothing: Foxtrail retries and warns administrators well before it matters.

## Collector

**The Collector logs errors from Foxtrail.**

- 401: the ingestion token is missing or wrong. Create a new one on **Integrations > Agent telemetry** and update `FOXTRAIL_OTEL_TOKEN`.
- 404: agent telemetry is off for the organization; turn it on on **Integrations > Agent telemetry**. A 404 for every path can also mean `FOXTRAIL_PUBLIC_URL` has a path or a trailing slash.
- 413: a request was over 5 MB after decompression. Lower `send_batch_max_size` of the `batch` processor.
- 415: the request was neither protobuf nor JSON. Keep `encoding: proto` on the `otlphttp/foxtrail` exporter.
