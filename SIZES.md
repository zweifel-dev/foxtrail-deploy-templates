# Sizes

Every template takes one setting, `size`, with three values. Pick by seats (anyone who signs in to Foxtrail) and by how many repositories Foxtrail indexes, whichever is bigger. Above 1,000 seats or 5,000 repositories, email support@foxtrail.tech.

| Size | Seats | Repositories | Foxtrail and its code search | Delivery collector | `/data` disk | PostgreSQL 16 |
| --- | --- | --- | --- | --- | --- | --- |
| `small` | 5 to 50 | up to 300 | 2 vCPU, 8 GiB | 0.5 vCPU, 2 GiB | 100 GiB | 2 vCPU, 4 GiB, 50 GiB, one zone |
| `medium` | 50 to 250 | up to 1,500 | 4 vCPU, 16 GiB | 1 vCPU, 4 GiB | 250 GiB | 2 vCPU, 8 GiB, 100 GiB, standby in a second zone |
| `large` | 250 to 1,000 | up to 5,000 | 8 vCPU, 32 GiB | 2 vCPU, 8 GiB | 500 GiB | 4 vCPU, 16 GiB, 200 GiB, standby in a second zone |

These are starting points, not measurements. The busiest time is the first full sync of your repositories: watch memory and disk then, and raise one setting if you need to. Every template lets you override a single number (for example a bigger disk on a small install with large repositories) without changing size.

Every size runs one copy of each part. Changing size later is one setting and one restart.

## What each template makes of it

| Template | small | medium | large |
| --- | --- | --- | --- |
| Kubernetes (Helm): requests, memory limit | Foxtrail 1 CPU, 4 GiB (16 GiB); search 0.25 CPU, 1 GiB (4 GiB); delivery collector 0.5 CPU, 1 GiB (4 GiB) | Foxtrail 3 CPU, 12 GiB (24 GiB); search 1 CPU, 4 GiB (8 GiB); delivery collector 1 CPU, 4 GiB (8 GiB) | Foxtrail 6 CPU, 24 GiB (48 GiB); search 2 CPU, 8 GiB (16 GiB); delivery collector 2 CPU, 8 GiB (16 GiB) |
| One VM (Docker) | 4 vCPU, 16 GiB, 150 GiB disk | 8 vCPU, 32 GiB, 350 GiB disk | not offered: use a cluster or container service |

On Kubernetes, the requests are what the scheduler reserves and the limits are the ceiling, so `small` fits on a node with less to spare than the table above. On one VM, the machine holds everything, PostgreSQL included unless you point it at a managed database.

The cloud templates in this catalog add their own rows (instance types, database tiers) in their READMEs.
