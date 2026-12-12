# What runs

The parts of a Foxtrail installation, how they connect, and the sizes the templates start from.

```text
                 people, MCP clients, GitHub webhooks
                                 |
                                 v  HTTPS 443
                     +-----------------------+
                     |   load balancer       |   ALB (EKS: Ingress; ECS: the module's)
                     |   or Caddy (trial)    |   health check GET /healthz
                     +-----------+-----------+
                                 |  HTTP 8000
   +-----------------------------v------------------------------+
   |  Foxtrail pod (EKS) or task (ECS): one copy                 |
   |                                                             |
   |   foxtrail   migrates the database, then serves on 8000     |
   |      |                                                      |
   |      |  http://127.0.0.1:6070  (inside the pod only)        |
   |      v                                                      |
   |   zoekt      code search over the index                     |
   |                                                             |
   |   both run as uid 1000 and share /data (EBS or EFS)         |
   +------+------------------------------+-----------------------+
          |                              |
          | HTTP 8080 (inside only)      | PostgreSQL 5432, TLS
          v                              v
   +--------------+              +------------------------------+
   |  DevLake     |------------->|  your PostgreSQL 16 (RDS)    |
   |  one copy    |  schema      |  database foxtrail           |
   +--------------+  devlake     +------------------------------+

   optional: OpenTelemetry Collector (OTLP 4317 and 4318 from your agents)
             sends to Foxtrail's public address, and to Datadog or New Relic
```

| Container | Image | Port | Who reaches it |
| --- | --- | --- | --- |
| `foxtrail` | `ghcr.io/zweifel-dev/foxtrail` | 8000 | The load balancer; the Collector through the public address |
| `zoekt` | the same image, running `zoekt-webserver` | 6070 on 127.0.0.1 | Only `foxtrail`, inside the same pod or task |
| `devlake` | `apache/devlake:v1.0.3-beta18` | 8080 | Only `foxtrail` (a ClusterIP Service on EKS, a Cloud Map name on ECS). Never the load balancer: DevLake's API has no authentication |
| `collector` (optional) | `otel/opentelemetry-collector-contrib:0.166.0` | 4317 (gRPC), 4318 (HTTP) | Your coding agents |
| PostgreSQL | yours (RDS for PostgreSQL 16 recommended) | 5432 | `foxtrail` and `devlake` |

The Foxtrail image is `linux/amd64` only. The chart schedules it on amd64 nodes and the ECS task asks for `X86_64`.

## Sizing

The templates start from the requests and sizes below. They are starting points, not measurements: watch memory and disk during the first full sync of your repositories, which is the busiest time, and raise them if you need to.

| Part | EKS chart (`resources`, `persistence`) | ECS module |
| --- | --- | --- |
| `foxtrail` | 1 CPU and 4 GiB requested, memory limit 16 GiB | 2 vCPU and 8 GiB for the task (`foxtrail_cpu`, `foxtrail_memory`), shared with zoekt |
| `zoekt` | 0.25 CPU and 1 GiB requested, memory limit 4 GiB | 1 GiB reserved inside the task (`zoekt_memory_reservation`) |
| `devlake` | 0.5 CPU and 1 GiB requested, memory limit 4 GiB | 0.5 vCPU and 2 GiB (`devlake_cpu`, `devlake_memory`) |
| `collector` (optional) | 0.1 CPU and 256 MiB requested, memory limit 512 MiB | 0.25 vCPU and 512 MiB (`collector_cpu`, `collector_memory`) |
| `/data` (git mirrors and the search index) | 100 GiB EBS volume (`persistence.size`) | EFS, which grows as needed |

`/data` holds a mirror of every repository Foxtrail indexes plus the index built from them, so it grows with the size of your repositories. The PostgreSQL database holds Foxtrail's and DevLake's data; the templates don't create or size it ([Database setup](database.md)).
