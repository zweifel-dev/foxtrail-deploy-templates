# Run the containers

Run Foxtrail's images on any platform that runs OCI containers, such as Nomad, Docker Swarm or your cloud's container service. Check [Prerequisites](prerequisites.md) and create the database first: [Database setup](database.md).

## What to run

| Container | Image | Port | Copies |
| --- | --- | --- | --- |
| Foxtrail | `ghcr.io/zweifel-dev/foxtrail:<version>` | 8000 | exactly 1 |
| Foxtrail's code search | the same image | 6070 | 1, beside Foxtrail |
| Foxtrail's delivery collector | `apache/devlake:v1.0.3-beta18` | 8080 | exactly 1 |
| OpenTelemetry Collector (optional) | `otel/opentelemetry-collector-contrib:0.166.0` | 4317 (gRPC), 4318 (HTTP) | 1 |

The templates also use `postgres:16.16` (to create the database) and, on one machine, `caddy:2.11.9`. The images are `linux/amd64` only. Pin a Foxtrail version tag ([Versions](../README.md#versions-and-support)). Run Foxtrail and its code search in one group (a pod, task or allocation) that shares the `/data` volume. Starting sizes are in [SIZES.md](../SIZES.md).

## Foxtrail

- **Command:** none. The image migrates the database, then serves HTTP on 8000.
- **Environment:** the settings in the [Configuration reference](configuration.md). For secrets mounted as files, use `FOXTRAIL_LICENSE_KEY_FILE` and `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`. Also point Foxtrail at the other two containers: `FOXTRAIL_ZOEKT_URL` (such as `http://127.0.0.1:6070`) and `FOXTRAIL_DEVLAKE_URL` (such as `http://devlake:8080`), and set `FOXTRAIL_SCHEDULER_ENABLED=true`.
- **Storage:** a persistent `/data` and a writable `/tmp`, as uid and gid 1000. Keep the root filesystem writable.
- **Health:** readiness `GET /healthz`; liveness `GET /livez` with the header `Host: localhost`. Allow 15 minutes at the first start, which migrates the database before the port opens.
- **Deploys:** stop the old copy before starting the new one ([One copy](operations.md#one-copy)).

## Code search

```sh
zoekt-webserver -index /data/index -listen 127.0.0.1:6070 -rpc -html=false
```

Mount the same `/data`, as uid 1000. If it doesn't share a network with Foxtrail, listen on `:6070` and keep it off public networks. Health: `wget -q -O /dev/null http://127.0.0.1:6070/healthz` inside the container.

## Delivery collector

- **Environment:** `DB_URL` (the URL in [Database setup](database.md#connection-urls)) and `ENCRYPTION_SECRET` ([how to make it](configuration.md#generated-for-you)), both secret. Plus `PLUGIN_DIR=bin/plugins`, `REMOTE_PLUGIN_DIR=python/plugins`, `MODE=release`, `LOGGING_DIR=/app/logs`, `TZ=UTC`.
- **User:** uid and gid 1010. It writes logs under `/app/logs`.
- **Health:** `GET /version` on 8080. Allow about 10 minutes at start for its migration.
- **Network:** reachable only from Foxtrail. It has no sign-in, so never put it behind the load balancer.

## OpenTelemetry Collector (optional)

Run it with `--config=/etc/otelcol/config.yaml` and one of the files in `collector/` mounted there, with the settings in [Collector](configuration.md#collector). Health: `GET /` on 13133.

## In front of Foxtrail

Use a load balancer or reverse proxy that ends TLS for your host name and forwards to Foxtrail on 8000. Health-check `GET /healthz` for 200. Pass the client's `Host` header through: Foxtrail rejects other host names with 400.

## Check it worked

`https://<your host>/healthz` answers 200. Open your address and sign in as the initial administrator. If it doesn't work, see [Troubleshooting](troubleshooting.md).

Next: [After you sign in](../README.md#after-you-sign-in).
