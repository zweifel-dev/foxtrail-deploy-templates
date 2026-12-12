# Run the containers

Run Foxtrail's images on any platform that runs OCI containers, such as Nomad, Docker Swarm or your cloud's container service. Check [Prerequisites](prerequisites.md) and create the database first: [Database setup](database.md).

## What to run

| Container | Image | Port | Copies |
| --- | --- | --- | --- |
| `foxtrail` | `ghcr.io/zweifel-dev/foxtrail:<version>` | 8000 | exactly 1 |
| `zoekt` | the same image | 6070 | 1, with `foxtrail` |
| `devlake` | `apache/devlake:v1.0.3-beta18` | 8080 | exactly 1 |
| `collector` (optional) | `otel/opentelemetry-collector-contrib:0.166.0` | 4317 (gRPC), 4318 (HTTP) | 1 |

The images are `linux/amd64` only. Pin a Foxtrail version tag ([Versions](../README.md#versions-and-support)). Run `foxtrail` and `zoekt` in one group (a pod, task or allocation) that shares the `/data` volume. Starting sizes are in [Sizing](architecture.md#sizing).

## foxtrail

- **Command:** none. The image migrates the database, then serves HTTP on 8000.
- **Environment:** see the [Configuration reference](configuration.md). Set `FOXTRAIL_ZOEKT_URL` (such as `http://127.0.0.1:6070`) and `FOXTRAIL_DEVLAKE_URL` (such as `http://devlake:8080`). For secrets mounted as files, use `FOXTRAIL_LICENSE_KEY_FILE` and `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE`.
- **Storage:** a persistent `/data` and a writable `/tmp`, as uid and gid 1000. Keep the root filesystem writable.
- **Health:** readiness `GET /healthz`; liveness `GET /livez` with the header `Host: localhost`. Allow 15 minutes at the first start, which migrates the database before the port opens.
- **Deploys:** stop the old copy before starting the new one. Two copies would both write `/data` ([One copy](operations.md#one-copy)).

## zoekt

```sh
zoekt-webserver -index /data/index -listen 127.0.0.1:6070 -rpc -html=false
```

Mount the same `/data`, as uid 1000. If it doesn't share a network with `foxtrail`, listen on `:6070` and keep it off public networks. Health: `/healthz` and `/readyz` on 6070, for example `wget -q -O /dev/null http://127.0.0.1:6070/healthz` inside the container.

## devlake

- **Environment:** `DB_URL` and `ENCRYPTION_SECRET` (secret), plus `PLUGIN_DIR=bin/plugins`, `REMOTE_PLUGIN_DIR=python/plugins`, `MODE=release`, `LOGGING_DIR=/app/logs`, `TZ=UTC` ([DevLake settings](configuration.md#devlake)).
- **User:** uid and gid 1010. It writes logs under `/app/logs`.
- **Health:** `GET /version` on 8080. Allow about 10 minutes at start for its migration.
- **Network:** reachable only from `foxtrail`. Its API has no authentication, so never put it behind the load balancer.

## collector (optional)

Run it with `--config=/etc/otelcol/config.yaml` and one of the files in `collector/` mounted there. Set `FOXTRAIL_PUBLIC_URL`, `FOXTRAIL_OTEL_TOKEN` and the vendor key ([Collector settings](configuration.md#collector)). Health: `GET /` on 13133. Agents send to it on 4318 or 4317.

## In front of Foxtrail

Use a load balancer or reverse proxy that ends TLS for your host name and forwards to `foxtrail` on 8000. Health-check `GET /healthz` for 200. Pass the client's `Host` header through: Foxtrail rejects other host names with 400.

## Check it worked

`https://<your host>/healthz` answers 200. Open your address and sign in as the initial administrator. If it doesn't work, see [Troubleshooting](troubleshooting.md).

Next, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations), [give people access](https://foxtrail.tech/docs/administration/users-and-roles), and have each engineer [set up their AI tool](https://foxtrail.tech/docs/get-started/connect-claude-code). Read [Upgrades, health checks and backups](operations.md) before your first upgrade.
