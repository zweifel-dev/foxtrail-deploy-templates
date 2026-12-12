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

The chart and the templates take one setting, `size` (`small`, `medium` or `large`), which sets CPU, memory and the `/data` disk. [SIZES.md](../SIZES.md) has the table and which size fits how many seats and repositories. Watch memory and disk during the first full sync, the busiest time, and raise a single value if you need to:

| Part | Chart value that overrides the size |
| --- | --- |
| `foxtrail` | `resources.foxtrail` |
| `zoekt` | `resources.zoekt` |
| `devlake` | `devlake.resources` |
| `collector` (optional, 0.1 CPU and 256 MiB requested, 512 MiB limit at every size) | `collector.resources` |
| `/data` (git mirrors and search index, grows with your repositories) | `persistence.size` |

The templates size the database only where they create it.
