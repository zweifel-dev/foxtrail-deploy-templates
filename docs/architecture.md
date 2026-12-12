# What runs

```text
                 people, MCP clients, GitHub webhooks
                                 |
                                 v  HTTPS 443
                     +-----------------------+
                     |  load balancer,       |   health check GET /healthz
                     |  ingress or Caddy     |
                     +-----------+-----------+
                                 |  HTTP 8000
   +-----------------------------v------------------------------+
   |  Foxtrail pod or task: one copy                             |
   |                                                             |
   |   foxtrail   migrates the database, then serves on 8000     |
   |      |                                                      |
   |      |  http://127.0.0.1:6070  (inside the pod only)        |
   |      v                                                      |
   |   zoekt      code search over the index                     |
   |                                                             |
   |   both run as uid 1000 and share the /data volume           |
   +------+------------------------------+-----------------------+
          |                              |
          | HTTP 8080 (inside only)      | PostgreSQL 5432, TLS
          v                              v
   +--------------+              +------------------------------+
   |  DevLake     |------------->|  your PostgreSQL 16          |
   |  one copy    |  schema      |  database foxtrail           |
   +--------------+  devlake     +------------------------------+

   optional: OpenTelemetry Collector (OTLP 4317 and 4318 from your agents)
             sends to Foxtrail's public address, and to Datadog or New Relic
```

| Container | Image | Port | Who reaches it |
| --- | --- | --- | --- |
| `foxtrail` | `ghcr.io/zweifel-dev/foxtrail` | 8000 | The load balancer; the Collector through the public address |
| `zoekt` | the same image, running `zoekt-webserver` | 6070 on 127.0.0.1 | Only `foxtrail`, inside the same pod or task |
| `devlake` | `apache/devlake:v1.0.3-beta18` | 8080 | Only `foxtrail`, on an internal address. Never the load balancer: DevLake's API has no authentication |
| `collector` (optional) | `otel/opentelemetry-collector-contrib:0.166.0` | 4317 (gRPC), 4318 (HTTP) | Your coding agents |
| PostgreSQL | yours, version 16 | 5432 | `foxtrail` and `devlake` |

The Foxtrail image is `linux/amd64` only.

## Sizing

The chart's starting values. Watch memory and disk during the first full sync, the busiest time, and raise them as needed.

| Part | Requested | Memory limit | Chart value |
| --- | --- | --- | --- |
| `foxtrail` | 1 CPU, 4 GiB | 16 GiB | `resources.foxtrail` |
| `zoekt` | 0.25 CPU, 1 GiB | 4 GiB | `resources.zoekt` |
| `devlake` | 0.5 CPU, 1 GiB | 4 GiB | `devlake.resources` |
| `collector` (optional) | 0.1 CPU, 256 MiB | 512 MiB | `collector.resources` |
| `/data` (git mirrors and search index) | 100 GiB | | `persistence.size` |

For a large estate, plan on about 4 vCPU and 16 GiB for Foxtrail and 200 GiB for `/data`, which grows with your repositories. The templates don't size the database.
