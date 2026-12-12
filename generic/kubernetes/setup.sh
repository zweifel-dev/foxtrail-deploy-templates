#!/usr/bin/env bash
# Creates the Kubernetes Secrets the Foxtrail chart reads, and optionally a
# PostgreSQL inside the cluster. Safe to run again: it keeps the secrets it
# generated before (the session secret, DevLake's encryption secret and the
# in-cluster database passwords), because changing them loses data.
#
#   setup.sh --license-key license.key --github-app-key github-app.pem \
#            --database-url 'postgresql://foxtrail:...@db.example.com:5432/foxtrail?sslmode=require' \
#            --devlake-database-url 'postgres://foxtrail_devlake:...@db.example.com:5432/foxtrail?sslmode=require&search_path=devlake'
#
#   setup.sh --license-key license.key --github-app-key github-app.pem --in-cluster-postgres
#
# Options:
#   --namespace NAME             default foxtrail (created if missing)
#   --license-key FILE           your Foxtrail license key
#   --github-app-key FILE        the GitHub App's private key (.pem)
#   --database-url URL           the foxtrail role's URL (database/create.sql made it)
#   --devlake-database-url URL   the foxtrail_devlake role's URL
#   --in-cluster-postgres        run PostgreSQL 16 in the namespace instead
#                                (small installs; you own its backups)
#   --postgres-size SIZE         its volume, default 50Gi
#   --storage-class NAME         its StorageClass, default the cluster's
#
# Needs kubectl pointed at the cluster, and openssl.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"

namespace=foxtrail
license_key=""
github_app_key=""
database_url=""
devlake_database_url=""
in_cluster=0
postgres_size=50Gi
storage_class=""

die() {
  echo "setup.sh: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --namespace) namespace="$2"; shift 2 ;;
    --license-key) license_key="$2"; shift 2 ;;
    --github-app-key) github_app_key="$2"; shift 2 ;;
    --database-url) database_url="$2"; shift 2 ;;
    --devlake-database-url) devlake_database_url="$2"; shift 2 ;;
    --in-cluster-postgres) in_cluster=1; shift ;;
    --postgres-size) postgres_size="$2"; shift 2 ;;
    --storage-class) storage_class="$2"; shift 2 ;;
    -h | --help) sed -n '2,28p' "$0"; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
done

[[ -f "$license_key" ]] || die "--license-key: no file '$license_key'"
[[ -f "$github_app_key" ]] || die "--github-app-key: no file '$github_app_key'"
if [[ "$in_cluster" == 1 ]]; then
  [[ -z "$database_url$devlake_database_url" ]] || die "use either --in-cluster-postgres or the two database URLs"
else
  [[ -n "$database_url" && -n "$devlake_database_url" ]] \
    || die "give --database-url and --devlake-database-url, or --in-cluster-postgres"
fi
command -v kubectl >/dev/null || die "kubectl not found"
command -v openssl >/dev/null || die "openssl not found"

# The value of KEY in Secret NAME, or empty.
existing() {
  kubectl get secret "$1" -n "$namespace" -o "jsonpath={.data.$2}" 2>/dev/null | base64 -d 2>/dev/null || true
}

# Keeps an existing value; otherwise prints a new one from the generator.
keep_or() {
  local value
  value="$(existing "$1" "$2")"
  if [[ -n "$value" ]]; then printf '%s' "$value"; else "${@:3}"; fi
}

hex() { openssl rand -hex 24; }
session_secret() { openssl rand -base64 48 | tr -d '\n'; }
# DevLake wants 128 upper-case letters.
devlake_secret() { openssl rand -base64 3000 | LC_ALL=C tr -dc '[:upper:]' | head -c 128; }

apply_secret() {
  kubectl create secret generic "$@" -n "$namespace" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
}

kubectl get namespace "$namespace" >/dev/null 2>&1 || kubectl create namespace "$namespace" >/dev/null

if [[ "$in_cluster" == 1 ]]; then
  postgres_password="$(keep_or foxtrail-postgres POSTGRES_PASSWORD hex)"
  foxtrail_db_password="$(keep_or foxtrail-postgres FOXTRAIL_DB_PASSWORD hex)"
  devlake_db_password="$(keep_or foxtrail-postgres DEVLAKE_DB_PASSWORD hex)"
  apply_secret foxtrail-postgres \
    --from-literal=POSTGRES_PASSWORD="$postgres_password" \
    --from-literal=FOXTRAIL_DB_PASSWORD="$foxtrail_db_password" \
    --from-literal=DEVLAKE_DB_PASSWORD="$devlake_db_password"
  kubectl create configmap foxtrail-db-init -n "$namespace" \
    --from-file=create.sql="$repo/database/create.sql" \
    --from-file=10-create.sh="$repo/compose/10-create.sh" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  sed -e "s/storage: 50Gi/storage: $postgres_size/" \
    -e "s/# storageClassName: STORAGE_CLASS/${storage_class:+storageClassName: $storage_class}/" \
    "$here/postgres.yaml" | kubectl apply -n "$namespace" -f - >/dev/null
  # The host name postgres is one Foxtrail's migration step accepts without TLS.
  database_url="postgresql://foxtrail:${foxtrail_db_password}@postgres:5432/foxtrail"
  devlake_database_url="postgres://foxtrail_devlake:${devlake_db_password}@postgres:5432/foxtrail?sslmode=disable&search_path=devlake"
  echo "PostgreSQL: StatefulSet postgres in namespace $namespace ($postgres_size)."
fi

admin_password="$(existing foxtrail FOXTRAIL_INITIAL_ADMIN_PASSWORD)"
new_admin=0
if [[ -z "$admin_password" ]]; then
  admin_password="$(openssl rand -base64 18 | tr -d '\n/+=')"
  new_admin=1
fi

apply_secret foxtrail \
  --from-literal=FOXTRAIL_DATABASE_URL="$database_url" \
  --from-literal=FOXTRAIL_SESSION_SECRET="$(keep_or foxtrail FOXTRAIL_SESSION_SECRET session_secret)" \
  --from-file=FOXTRAIL_LICENSE_KEY="$license_key" \
  --from-file=FOXTRAIL_GITHUB_APP_PRIVATE_KEY="$github_app_key" \
  --from-literal=FOXTRAIL_INITIAL_ADMIN_PASSWORD="$admin_password"

apply_secret foxtrail-devlake \
  --from-literal=DB_URL="$devlake_database_url" \
  --from-literal=ENCRYPTION_SECRET="$(keep_or foxtrail-devlake ENCRYPTION_SECRET devlake_secret)"

echo "Secrets foxtrail and foxtrail-devlake are in namespace $namespace."
if [[ "$new_admin" == 1 ]]; then
  echo "The first administrator's one-time password (changed at first sign-in): $admin_password"
fi
echo "Back up FOXTRAIL_SESSION_SECRET (Secret foxtrail) and ENCRYPTION_SECRET (Secret foxtrail-devlake):"
echo "with other values, Foxtrail and DevLake can't read the connections they stored."
