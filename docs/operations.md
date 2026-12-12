# Upgrades, health checks and backups

Running Foxtrail after the install: how to upgrade and roll back, why there is one copy, what the health checks test, and what to back up.

## Upgrading and rolling back

To upgrade, change the version and apply:

- EKS: install the newer chart from this repository (its `appVersion` is the Foxtrail version it was tested with), or set `image.tag`, then `helm upgrade foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml`.
- ECS: change the module's `ref` to the newer tag (or set `image_tag`), then `terraform apply`.
- Compose: change `FOXTRAIL_VERSION` in `.env`, then `docker compose up -d`.

**Before every upgrade, take a database snapshot.** The new container runs `foxtrail migrate` before it serves. A migration that fails stops the container before it serves anything, and its log says why. A migration lock left behind by a start that was killed is released at the next start.

**To roll back, restore the snapshot you took before the upgrade, then install the previous version.** Never start an older image on a database a newer version has migrated: Foxtrail refuses a database that is behind it, but not one that is ahead, so the older version would start and might misbehave. This is also why the ECS service's circuit breaker stops a failing deployment without rolling it back.

### One copy of Foxtrail

Foxtrail runs as exactly one copy. The chart has no replica setting and uses the `Recreate` strategy; the ECS service runs one task with a minimum healthy of 0 and a maximum of 100 percent. The old copy stops before the new one starts, so each upgrade has a short outage while the new copy migrates and starts.

The reason: every Foxtrail process runs the repository sync, and its "one sync at a time" lock is held inside the process. Two copies would sync at the same time and both write the git mirrors and the index under `/data`. More than one copy waits for a job queue in Foxtrail and for storage several copies can share.

### Health checks

- Load balancer and readiness: `GET /healthz`. It answers 200 when the database answers and zoekt answers within two seconds, and 503 with `{"check": "database"}` or `{"check": "zoekt"}` otherwise. A failing check takes Foxtrail out of the load balancer.
- Liveness and startup: `GET /livez` (`probes.livenessPath` on EKS, `liveness_path` on ECS). It answers while the process serves and checks neither the database nor zoekt, so their outage does not restart Foxtrail. The startup probe allows 15 minutes for the first migration (`probes.startupFailureThreshold`); ECS ignores failing checks for 900 seconds after a task starts (`health_check_grace_seconds`).
- zoekt: `/healthz` and `/readyz` on 127.0.0.1:6070, asked with `wget` from inside the container.
- DevLake: `GET /version` on 8080.

On ECS, a task the load balancer marks unhealthy for long enough is replaced, so a long database outage does restart the Foxtrail task there.

## Backups

Back up:

- **The PostgreSQL database.** It holds all of Foxtrail's data and DevLake's `devlake` schema. On RDS, keep automated backups with point-in-time recovery on.
- **`FOXTRAIL_SESSION_SECRET`** and DevLake's **`ENCRYPTION_SECRET`**. Without them, the connection values Foxtrail stores and the tool tokens DevLake stores cannot be read.
- **The license key and the GitHub App's private key.** Both can be issued again, but keep them.

`/data` does not need a backup. It holds only git mirrors of your GitHub repositories (`/data/repos/...`) and the search index built from them (`/data/index`). When a mirror is missing, the next sync clones it again; every sync re-indexes every repository in scope; after each run Foxtrail corrects what it records as indexed to what zoekt serves. EBS snapshots or EFS backups are optional, for a faster recovery only.

After losing `/data`, press "Run now" on Code > Repositories. Until that sync finishes, code search, `list_commits`, `get_diff` and the features that read mirrors (line-level rework, deploy ancestry, decision discovery, review evidence) have no or partial results. The only data that cannot come back is a repository GitHub no longer has or the App can no longer read, which leaves the index anyway, and the synthetic demo's repositories, which are for trials only.

### Storage on ECS

The ECS module keeps `/data` on EFS, because EFS is the only persistent storage a Fargate task can mount that survives the task being replaced, possibly in another Availability Zone. Fargate's EBS support creates a new volume for each task, and a task's own storage is lost at every deploy, which would mean cloning and indexing every repository again on each upgrade. Both containers mount the same EFS access point as uid 1000, so no host setup is needed.

The cost is slower disk for `git` and indexing than a local EBS volume. zoekt notices new index files within a minute at worst. If the first full sync of a large estate is too slow (see Sync activity in Foxtrail), tell us: an EC2 variant with an EBS volume is the planned follow-up.
