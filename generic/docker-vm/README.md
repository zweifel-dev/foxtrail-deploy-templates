# Foxtrail on one Linux machine

Docker Compose on a single machine you run anywhere: on-premises, a VPS, or a cloud VM you made yourself. It's the cheapest production path and fits the [small and medium sizes](../../SIZES.md). AWS, Azure and Google Cloud have their own VM templates in this catalog that also create the machine, its disk snapshots and the database.

`install.sh` installs Docker, generates every password and secret, puts Caddy in front with a Let's Encrypt certificate, and sets up a nightly database dump. You give it three values.

| You need | |
| --- | --- |
| A machine | Ubuntu 24.04 or 22.04, or Debian 12, on amd64. Small: 4 vCPU, 16 GiB, 150 GiB disk. Medium: 8 vCPU, 32 GiB, 350 GiB disk. |
| A DNS name | pointing at the machine, with ports 80 and 443 open to the internet (or `--tls internal` for a private name) |
| A GitHub App and a license key | [Prerequisites](../../docs/prerequisites.md) |
| PostgreSQL | nothing: it runs on the machine. Or a managed PostgreSQL 16, made with [Database setup](../../docs/database.md) |

## 1. Get the templates

On the machine, check out a release tag:

```sh
# The newest release tag (0.2.0 is the first with this template).
sudo git clone --branch v0.2.0 https://github.com/zweifel-dev/foxtrail-deploy-templates /opt/foxtrail
```

## 2. Put the two secret files in place

```sh
sudo cp license.key github-app.pem /opt/foxtrail/compose/secrets/
```

## 3. Run the installer

```sh
sudo /opt/foxtrail/generic/docker-vm/install.sh \
  --host foxtrail.acme.example.com \
  --github-app-id 123456 \
  --admin-email platform-admin@acme.example.com
```

With a managed PostgreSQL 16, add `--database-host <host> --database-admin-user <admin>` and put the administrator's password in `DATABASE_ADMIN_PASSWORD` (for example `sudo DATABASE_ADMIN_PASSWORD=... /opt/foxtrail/...`): the installer creates the database and roles there itself. The first start migrates the database, which can take up to 15 minutes.

## 4. Sign in

Open `https://foxtrail.acme.example.com` and sign in as the administrator with the one-time password in `/opt/foxtrail/compose/.env` (`FOXTRAIL_INITIAL_ADMIN_PASSWORD`). Then, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations) and [give people access](https://foxtrail.tech/docs/administration/users-and-roles).

## Day to day

| To | Run |
| --- | --- |
| See what runs | `sudo foxtrail-compose ps` |
| Read Foxtrail's log | `sudo foxtrail-compose logs app` |
| Upgrade | `cd /opt/foxtrail && sudo git fetch --tags && sudo git checkout v<new>`, then run `install.sh` again (it keeps your settings) |
| Restart | `sudo foxtrail-compose restart` |

## Backups

- **The local database** is dumped every night at 03:30 to `/var/backups/foxtrail`, seven days kept. Copy that folder off the machine, or snapshot the disk.
- **`/opt/foxtrail/compose/.env`** holds the session secret and DevLake's encryption secret. Back it up once: without them, Foxtrail and DevLake can't read the connections they stored.
- **`/data`** (git mirrors and the search index) is rebuilt from your repositories if lost, so a disk snapshot is enough.

More: [Upgrades, health checks and backups](../../docs/operations.md), [Troubleshooting](../../docs/troubleshooting.md).
