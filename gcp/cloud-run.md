# Why there is no Cloud Run template

Cloud Run is a good fit for stateless web services. Foxtrail isn't one, so this catalog has no Cloud Run template. On Google Cloud, use [gcp/gke](gke/README.md) on GKE Autopilot (no nodes to manage) or [gcp/compute-engine-vm](compute-engine-vm/README.md) (one VM, the cheapest).

## What Foxtrail needs that Cloud Run makes hard

- **A persistent POSIX disk, shared by two containers.** Foxtrail keeps git mirrors and the code search index in `/data`, and its code search container reads the same files ([What runs](../docs/architecture.md)). Cloud Run has sidecars, but its only persistent POSIX option is an NFS share, which on Google Cloud means Filestore. Cloud Storage volumes don't behave like a local file system for `git`, and in-memory volumes are lost when the instance stops.
- **Always on.** Foxtrail syncs repositories and delivery data in the background, between requests. On Cloud Run that needs instance-based billing with one instance always running and at most one instance (Foxtrail runs one copy), billed for every second of the month.
- **The delivery collector, privately.** It has no sign-in of its own, so it must be reachable only by Foxtrail. It would be a second always-on Cloud Run service with internal ingress, reached through the VPC, and it still needs PostgreSQL on a private IP.

## What the shared disk would cost

The smallest Filestore shares, at the list prices on [Filestore pricing](https://cloud.google.com/filestore/pricing) (December 2026, 730 hours a month) and the sizes in [Filestore service tiers](https://cloud.google.com/filestore/docs/service-tiers):

| Tier | Smallest share | Approximate monthly cost |
| --- | --- | --- |
| Zonal | 100 GiB, which must use custom performance with at least 2,000 IOPS | about $61 (instance $20, capacity $12, IOPS $29) |
| Basic HDD | 1 TiB (smaller shares only through GKE's Filestore driver) | about $164 |

Small's `/data` on a balanced persistent disk costs $10 a month on GKE or is part of the VM's data disk. Filestore is also slower for `git` and indexing than a disk attached to the machine.

For `small`, the two always-on services (Foxtrail with its code search at 2 vCPU and 8 GiB, the delivery collector at 0.5 vCPU and 2 GiB) come to about $171 a month at $0.000018 per vCPU-second and $0.000002 per GiB-second ([Cloud Run pricing](https://cloud.google.com/run/pricing), instance-based billing, us-central1). With the zonal share ($61) and Cloud SQL ($89), that's about $321 a month, against about $196 on GKE Autopilot and $120 on one VM, with more parts that can fail. If Cloud Run is your platform's standard and you want to try it anyway, [Run the containers](../docs/containers.md) lists the images, ports, volumes and health checks.
