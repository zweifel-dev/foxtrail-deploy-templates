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
   |   Foxtrail      migrates the database, then serves on 8000  |
   |      |                                                      |
   |      |  port 6070, inside the pod only                      |
   |      v                                                      |
   |   code search   reads the index Foxtrail writes             |
   |                                                             |
   |   both run as uid 1000 and share the /data volume           |
   +------+------------------------------+-----------------------+
          |                              |
          | HTTP 8080 (inside only)      | PostgreSQL 5432, TLS
          v                              v
   +--------------------+        +------------------------------+
   | delivery collector |------->|  your PostgreSQL 16          |
   | one copy           |        |  database foxtrail           |
   +--------------------+        +------------------------------+

   optional: OpenTelemetry Collector (OTLP 4317 and 4318 from your agents)
             sends to Foxtrail's public address, and to Datadog or New Relic
```

| Part | Port | Who reaches it |
| --- | --- | --- |
| Foxtrail | 8000 | The load balancer; the Collector through the public address |
| Foxtrail's code search | 6070 | Only Foxtrail, inside the same pod or task |
| Foxtrail's delivery collector | 8080 | Only Foxtrail. Never the load balancer: it has no sign-in of its own |
| OpenTelemetry Collector (optional) | 4317 (gRPC), 4318 (HTTP) | Your coding agents |
| PostgreSQL 16 (yours) | 5432 | Foxtrail and its delivery collector |

The delivery collector gathers data from Jira, Jenkins, PagerDuty and your other delivery tools; Foxtrail sets it up when an administrator adds those tools on **Integrations**. The images and their names are in [Run the containers](containers.md).

## Sizing

The `size` setting (`small`, `medium` or `large`) sets CPU, memory and the `/data` disk: [SIZES.md](../SIZES.md). In the Helm chart, these values override one part of it:

| Part | Chart value |
| --- | --- |
| Foxtrail | `resources.foxtrail` |
| Code search | `resources.zoekt` |
| Delivery collector | `devlake.resources` |
| OpenTelemetry Collector (0.1 CPU and 256 MiB requested, 512 MiB limit at every size) | `collector.resources` |
| `/data` (git mirrors and the search index, grows with your repositories) | `persistence.size` |

The templates size the database only where they create it.
