#!/usr/bin/env bash
# foxtrail-bootstrap: installs Foxtrail on this VM, at every boot. Written by
# the startup script of gcp/compute-engine-vm; its settings are in
# /etc/foxtrail/bootstrap.env.
#
#   1. Clones foxtrail-deploy-templates at TEMPLATES_REF into /opt/foxtrail,
#      if it isn't there yet.
#   2. Waits, checking every 60 seconds, until the license key and the GitHub
#      App key have a value in Secret Manager, and writes them to
#      compose/secrets/license.key and compose/secrets/github-app.pem.
#   3. Writes the values Terraform generated into compose/.env when .env lacks
#      them.
#   4. Runs generic/docker-vm/install.sh, which is safe to run again.
#
# It reads the secrets with the VM's service account: an access token from the
# metadata server, then Secret Manager's REST API.
#
# Its log: sudo journalctl -u foxtrail-bootstrap
set -euo pipefail

# shellcheck source=/dev/null
. /etc/foxtrail/bootstrap.env

repo=/opt/foxtrail
secrets_dir="$repo/compose/secrets"
env_file="$repo/compose/.env"

token() {
  curl -fsS -H 'Metadata-Flavor: Google' \
    http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["access_token"])'
}

# Writes the latest version of secret $1 to file $2. Fails while the secret
# has no version (or the VM may not read it yet).
fetch_secret() {
  local response
  response="$(mktemp)"
  if ! curl -fsS -o "$response" -H "Authorization: Bearer $(token)" \
    "https://secretmanager.googleapis.com/v1/projects/$PROJECT/secrets/$1/versions/latest:access" 2>/dev/null; then
    rm -f "$response"
    return 1
  fi
  python3 - "$response" "$2.tmp" <<'PY'
import base64, json, sys
data = json.load(open(sys.argv[1]))["payload"]["data"]
data = data.replace("-", "+").replace("_", "/")
with open(sys.argv[2], "wb") as out:
    out.write(base64.b64decode(data + "=" * (-len(data) % 4)))
PY
  rm -f "$response"
  mv "$2.tmp" "$2"
}

umask 077

if [[ ! -d "$repo/.git" ]]; then
  command -v git >/dev/null || { apt-get update -qq && apt-get install -y -qq git >/dev/null; }
  git clone --quiet --branch "$TEMPLATES_REF" https://github.com/zweifel-dev/foxtrail-deploy-templates "$repo"
fi

mkdir -p "$secrets_dir"
settings="$(mktemp)"
trap 'rm -f "$settings"' EXIT
until fetch_secret "$LICENSE_SECRET" "$secrets_dir/license.key" &&
  fetch_secret "$GITHUB_APP_SECRET" "$secrets_dir/github-app.pem" &&
  fetch_secret "$SETTINGS_SECRET" "$settings"; do
  echo "Waiting for values in Secret Manager: $LICENSE_SECRET and $GITHUB_APP_SECRET (terraform output put_secrets). Checking again in 60 seconds."
  sleep 60
done

# The generated values, unless .env already has one: install.sh keeps what
# .env holds, and changing a secret Foxtrail or DevLake already used loses data.
touch "$env_file"
chmod 600 "$env_file"
database_admin_password=""
while IFS='=' read -r name value; do
  [[ -n "$name" ]] || continue
  if [[ "$name" == DATABASE_ADMIN_PASSWORD ]]; then
    database_admin_password="$value"
  elif ! grep -q "^$name=" "$env_file"; then
    printf '%s=%s\n' "$name" "$value" >>"$env_file"
  fi
done <"$settings"

args=(--host "$HOST" --github-app-id "$GITHUB_APP_ID" --admin-email "$ADMIN_EMAIL")
if [[ -n "$DATABASE_HOST" ]]; then
  args+=(--database-host "$DATABASE_HOST" --database-admin-user "$DATABASE_ADMIN_USER")
fi
DATABASE_ADMIN_PASSWORD="$database_admin_password" "$repo/generic/docker-vm/install.sh" "${args[@]}"
