#!/usr/bin/env bash
# Installs Foxtrail on one Linux machine with Docker Compose, for production:
# Caddy in front with a real certificate, the database on this machine (with
# a nightly dump) or a managed one, and containers that come back after a
# reboot. Run as root from a clone of this repository, checked out at a
# release tag. Safe to run again: it keeps .env and the secrets it generated,
# and applies any new options.
#
#   sudo generic/docker-vm/install.sh --host foxtrail.acme.example.com \
#     --github-app-id 123456 --admin-email platform-admin@acme.example.com
#
# Options:
#   --host NAME              the name people use; DNS must point it at this machine
#   --github-app-id ID       your GitHub App's id
#   --admin-email EMAIL      the first administrator
#   --tls acme|internal      acme (default): Let's Encrypt, needs ports 80 and 443
#                            open to the internet. internal: Caddy's own CA, for
#                            a private name
#   --database-host HOST     use a managed PostgreSQL 16 instead of the local one:
#   --database-admin-user NAME   its administrator, with the password in
#                            DATABASE_ADMIN_PASSWORD. install.sh runs
#                            database/create.sql there with two generated
#                            role passwords. Or, with the roles already made:
#   --database-url URL       the foxtrail and foxtrail_devlake roles' URLs
#   --devlake-database-url URL
#   --version TAG            the Foxtrail image tag (default: this release's)
#   --no-start               write the settings, start nothing
#
# Before the first start, put your license key in compose/secrets/license.key
# and the GitHub App's private key in compose/secrets/github-app.pem (or let a
# cloud template's fetch script put them there).
#
# Supports Ubuntu 22.04 and 24.04 and Debian 12 on amd64.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
compose_dir="$repo/compose"
env_file="$compose_dir/.env"
override="$compose_dir/compose.override.yaml"
backup_dir=/var/backups/foxtrail

host=""
github_app_id=""
admin_email=""
tls=acme
database_url=""
devlake_database_url=""
database_host=""
database_admin_user=""
version=""
start=1

die() {
  echo "install.sh: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) host="$2"; shift 2 ;;
    --github-app-id) github_app_id="$2"; shift 2 ;;
    --admin-email) admin_email="$2"; shift 2 ;;
    --tls) tls="$2"; shift 2 ;;
    --database-host) database_host="$2"; shift 2 ;;
    --database-admin-user) database_admin_user="$2"; shift 2 ;;
    --database-url) database_url="$2"; shift 2 ;;
    --devlake-database-url) devlake_database_url="$2"; shift 2 ;;
    --version) version="$2"; shift 2 ;;
    --no-start) start=0; shift ;;
    -h | --help) sed -n '2,35p' "$0"; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
done

[[ "$(id -u)" == 0 ]] || die "run as root (sudo)"
[[ "$(uname -m)" == x86_64 ]] || die "the Foxtrail image is amd64 only; this machine is $(uname -m)"
[[ "$tls" == acme || "$tls" == internal ]] || die "--tls is acme or internal"
if [[ -n "$database_url$devlake_database_url" && ( -z "$database_url" || -z "$devlake_database_url" ) ]]; then
  die "give both --database-url and --devlake-database-url"
fi
if [[ -n "$database_host" ]]; then
  [[ -z "$database_url" ]] || die "use either --database-host or the two database URLs"
  [[ -n "$database_admin_user" ]] || die "--database-host needs --database-admin-user"
  [[ -n "${DATABASE_ADMIN_PASSWORD:-}" ]] || die "--database-host needs DATABASE_ADMIN_PASSWORD in the environment"
fi

# Settings already in .env win over nothing, and lose to options given now.
env_get() {
  [[ -f "$env_file" ]] && sed -n "s/^$1=//p" "$env_file" | tail -n 1 || true
}
host="${host:-$(env_get FOXTRAIL_HOST)}"
github_app_id="${github_app_id:-$(env_get FOXTRAIL_GITHUB_APP_ID)}"
admin_email="${admin_email:-$(env_get FOXTRAIL_INITIAL_ADMIN_EMAIL)}"
database_url="${database_url:-$(env_get FOXTRAIL_DATABASE_URL)}"
devlake_database_url="${devlake_database_url:-$(env_get DEVLAKE_DATABASE_URL)}"
default_version="$(sed -n 's/^FOXTRAIL_VERSION=//p' "$compose_dir/.env.example")"
version="${version:-$(env_get FOXTRAIL_VERSION)}"
version="${version:-$default_version}"
[[ -n "$host" ]] || die "--host is required"
[[ "$github_app_id" =~ ^[0-9]+$ ]] || die "--github-app-id must be a number"
[[ "$admin_email" == *@* ]] || die "--admin-email is required"

install_docker() {
  if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    return
  fi
  echo "Installing Docker Engine from Docker's apt repository."
  # shellcheck disable=SC1091
  . /etc/os-release
  case "$ID" in
    ubuntu | debian) ;;
    *) die "install Docker Engine and the compose plugin yourself on $ID, then run this again" ;;
  esac
  apt-get update -qq
  apt-get install -y -qq ca-certificates curl openssl >/dev/null
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID $VERSION_CODENAME stable" \
    >/etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin >/dev/null
  systemctl enable --now docker
}

# Sets NAME=value in .env, replacing an existing line.
env_set() {
  local name="$1" value="$2" tmp
  tmp="$(mktemp)"
  grep -v "^$name=" "$env_file" >"$tmp" || true
  printf '%s=%s\n' "$name" "$value" >>"$tmp"
  cat "$tmp" >"$env_file"
  rm -f "$tmp"
}

# Generates NAME once; never changes it afterwards.
env_generate() {
  local name="$1"
  shift
  [[ -n "$(env_get "$name")" ]] || env_set "$name" "$("$@")"
}

hex() { openssl rand -hex 24; }
session_secret() { openssl rand -base64 48 | tr -d '\n'; }
devlake_secret() { openssl rand -base64 3000 | LC_ALL=C tr -dc '[:upper:]' | head -c 128; }
admin_password() { openssl rand -base64 18 | tr -d '\n/+='; }

install_docker

umask 077
touch "$env_file"
chmod 600 "$env_file"
env_set FOXTRAIL_IMAGE ghcr.io/zweifel-dev/foxtrail
env_set FOXTRAIL_VERSION "$version"
env_set FOXTRAIL_HOST "$host"
env_set FOXTRAIL_TLS "$tls"
env_set FOXTRAIL_PUBLIC_URL "https://$host"
env_set FOXTRAIL_GITHUB_APP_ID "$github_app_id"
env_set FOXTRAIL_INITIAL_ADMIN_EMAIL "$admin_email"
env_generate POSTGRES_PASSWORD hex
env_generate FOXTRAIL_DB_PASSWORD hex
env_generate DEVLAKE_DB_PASSWORD hex
env_generate FOXTRAIL_SESSION_SECRET session_secret
env_generate DEVLAKE_ENCRYPTION_SECRET devlake_secret
env_generate FOXTRAIL_INITIAL_ADMIN_PASSWORD admin_password

if [[ -n "$database_host" ]]; then
  # Creates (or updates) the database, the two roles and DevLake's schema on
  # the managed server, with the role passwords generated above.
  echo "Creating the database and roles on $database_host."
  docker run --rm -v "$repo/database/create.sql:/create.sql:ro" \
    -e PGHOST="$database_host" -e PGUSER="$database_admin_user" -e PGPASSWORD="$DATABASE_ADMIN_PASSWORD" \
    -e PGDATABASE=postgres -e PGSSLMODE=require \
    "$(grep -E '^ +image: postgres:' "$compose_dir/compose.yaml" | head -n 1 | awk '{print $2}')" \
    psql -q -v foxtrail_password="$(env_get FOXTRAIL_DB_PASSWORD)" \
      -v devlake_password="$(env_get DEVLAKE_DB_PASSWORD)" -f /create.sql
  database_url="postgresql://foxtrail:$(env_get FOXTRAIL_DB_PASSWORD)@${database_host}:5432/foxtrail?sslmode=require"
  devlake_database_url="postgres://foxtrail_devlake:$(env_get DEVLAKE_DB_PASSWORD)@${database_host}:5432/foxtrail?sslmode=require&search_path=devlake"
fi

compose_files=(-f "$compose_dir/compose.yaml")
if [[ -n "$database_url" ]]; then
  env_set FOXTRAIL_DATABASE_URL "$database_url"
  env_set DEVLAKE_DATABASE_URL "$devlake_database_url"
  # Leaves the local PostgreSQL out and points Foxtrail and DevLake at yours.
  cat >"$override" <<'YAML'
# Written by generic/docker-vm/install.sh: a managed PostgreSQL instead of the
# local one. Delete this file and run install.sh without the URLs to go back.
services:
  postgres:
    profiles: ["local-database-off"]
  app:
    environment:
      FOXTRAIL_DATABASE_URL: ${FOXTRAIL_DATABASE_URL}
    depends_on: !override
      zoekt:
        condition: service_started
  devlake:
    environment:
      DB_URL: ${DEVLAKE_DATABASE_URL}
    depends_on: !reset {}
YAML
  compose_files+=(-f "$override")
else
  rm -f "$override"
fi

# foxtrail-compose: docker compose with this installation's files and profile,
# for day-to-day use (foxtrail-compose ps, foxtrail-compose logs app).
cat >/usr/local/bin/foxtrail-compose <<SH
#!/bin/sh
exec docker compose --project-directory "$compose_dir" ${compose_files[*]} --profile https "\$@"
SH
chmod 755 /usr/local/bin/foxtrail-compose

# Nightly dump of the local database, seven kept. A managed database has its
# own backups.
if [[ -z "$database_url" ]]; then
  mkdir -p "$backup_dir"
  cat >/etc/systemd/system/foxtrail-backup.service <<UNIT
[Unit]
Description=Dump Foxtrail's PostgreSQL database
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c '/usr/local/bin/foxtrail-compose exec -T postgres pg_dump -U postgres -Fc foxtrail > $backup_dir/foxtrail-\$(date +%%Y%%m%%d).dump && find $backup_dir -name "foxtrail-*.dump" -mtime +7 -delete'
UNIT
  cat >/etc/systemd/system/foxtrail-backup.timer <<UNIT
[Unit]
Description=Dump Foxtrail's PostgreSQL database every night

[Timer]
OnCalendar=*-*-* 03:30:00
Persistent=true

[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload
  systemctl enable --now foxtrail-backup.timer >/dev/null
else
  systemctl disable --now foxtrail-backup.timer >/dev/null 2>&1 || true
fi

secrets_missing=0
for f in license.key github-app.pem; do
  if [[ ! -s "$compose_dir/secrets/$f" ]]; then
    echo "Missing: $compose_dir/secrets/$f"
    secrets_missing=1
  fi
done
# Foxtrail runs as uid 1000 and must read them.
chmod 644 "$compose_dir"/secrets/license.key "$compose_dir"/secrets/github-app.pem 2>/dev/null || true

if [[ "$start" == 0 || "$secrets_missing" == 1 ]]; then
  echo "Settings written to $env_file. Start with: foxtrail-compose up -d --wait"
  exit 0
fi

echo "Starting Foxtrail $version. The first start migrates the database (up to 15 minutes)."
foxtrail-compose pull -q
foxtrail-compose up -d --wait --wait-timeout 1200
echo
echo "Foxtrail is up at https://$host"
echo "First sign-in: $admin_email with the one-time password in $env_file (FOXTRAIL_INITIAL_ADMIN_PASSWORD)."
