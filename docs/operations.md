# Upgrades, health checks and backups

## Upgrade

1. Take a database snapshot. It's the only way to roll back.
2. Change the version:
   - Helm chart: use the newer chart from this repository, or set `image.tag`, then run `helm upgrade foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml`.
   - Containers: change the tag of `foxtrail` and `zoekt`, stop the old copy, start the new one.
   - Compose: change `FOXTRAIL_VERSION` in `.env`, then run `docker compose up -d`.
3. Check [CHANGELOG.md](../CHANGELOG.md) for upgrade steps.

The new container migrates the database before it serves. If the migration fails, the container stops and its log says why. A lock left by a killed start is released at the next start.

## Roll back

Restore the snapshot, then install the previous version. Never start an older image on a database a newer version migrated: Foxtrail doesn't refuse it and may misbehave.

## One copy

Foxtrail runs as exactly one copy, and the old copy stops before the new one starts (the chart's `Recreate` strategy). Two copies would sync repositories at the same time and both write `/data`. Each upgrade has a short outage.

## Health checks

| Check | Path | What it tests |
| --- | --- | --- |
| Load balancer, readiness | `GET /healthz` | 200 when the database answers and zoekt answers within 2 seconds. Otherwise 503 with `{"check": "database"}` or `{"check": "zoekt"}`. |
| Liveness, startup | `GET /livez` (`probes.livenessPath`) | The process serves. Doesn't check the database or zoekt, so their outage doesn't restart Foxtrail. The startup probe allows 15 minutes (`probes.startupFailureThreshold` x 10 seconds). |
| zoekt | `/healthz`, `/readyz` on 127.0.0.1:6070 | Asked with `wget` inside the container. |
| DevLake | `GET /version` on 8080 | |

## Backups

Back up:

- **The database.** It holds all of Foxtrail's and DevLake's data. Keep point-in-time recovery on.
- **`FOXTRAIL_SESSION_SECRET` and `ENCRYPTION_SECRET`.** Without them, stored connections and tool tokens can't be read.
- **The license key and the GitHub App's private key.**

`/data` needs no backup: it holds git mirrors and the search index, which the next sync rebuilds. After losing it, press **Run now** on **Code > Repositories**. Until that sync finishes, code search, `list_commits`, `get_diff` and the features that read mirrors (line-level rework, deploy ancestry, decision discovery, review evidence) return partial results.
