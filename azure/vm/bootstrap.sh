#!/usr/bin/env bash
# foxtrail-bootstrap: run by foxtrail-bootstrap.service on the VM azure/vm
# creates, at the first boot and every boot after. Safe to run again.
#
#  1. Mounts the data disk (LUN 0) at /var/lib/docker, formatting it only if
#     it has no file system, before Docker is installed.
#  2. Clones this repository at FOXTRAIL_TEMPLATES_REF into /opt/foxtrail.
#  3. Waits until the license key and the GitHub App key are in Key Vault,
#     reading them with the VM's managed identity, and writes them to
#     /opt/foxtrail/compose/secrets/.
#  4. Runs generic/docker-vm/install.sh, with the managed database's
#     administrator when there is one.
#
# Settings come from /etc/foxtrail/bootstrap.env (written by cloud-init).

set -euo pipefail

: "${FOXTRAIL_VAULT_URI:?}" "${FOXTRAIL_TEMPLATES_REF:?}" "${FOXTRAIL_HOST:?}"
: "${FOXTRAIL_GITHUB_APP_ID:?}" "${FOXTRAIL_ADMIN_EMAIL:?}"
FOXTRAIL_DATABASE_HOST="${FOXTRAIL_DATABASE_HOST:-}"
FOXTRAIL_DATABASE_ADMIN_USER="${FOXTRAIL_DATABASE_ADMIN_USER:-}"

repo=/opt/foxtrail
mount_point=/var/lib/docker

log() { echo "foxtrail-bootstrap: $*"; }

mount_data_disk() {
  local disk="" link uuid
  if mountpoint -q "$mount_point"; then
    return
  fi
  # The disk is attached after the VM is created: wait for it.
  for _ in $(seq 1 120); do
    for link in /dev/disk/azure/data/by-lun/0 /dev/disk/azure/scsi1/lun0; do
      if [[ -e "$link" ]]; then
        disk="$(readlink -f "$link")"
        break 2
      fi
    done
    sleep 5
  done
  [[ -n "$disk" ]] || { log "no data disk at LUN 0 after 10 minutes"; exit 1; }
  if ! blkid "$disk" >/dev/null 2>&1; then
    log "formatting $disk"
    mkfs.ext4 -q -L foxtrail-data "$disk"
  fi
  uuid="$(blkid -s UUID -o value "$disk")"
  mkdir -p "$mount_point"
  if ! grep -q "UUID=$uuid" /etc/fstab; then
    echo "UUID=$uuid $mount_point ext4 defaults,nofail,discard 0 2" >>/etc/fstab
  fi
  mount "$mount_point"
  log "data disk $disk mounted at $mount_point"
}

# An access token for Key Vault from the instance metadata service.
token() {
  curl -fsS -H Metadata:true \
    'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net' |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["access_token"])'
}

# Writes secret NAME's value to FILE. Fails while the secret has no value.
fetch_secret() {
  local name="$1" file="$2" access tmp
  access="$(token)" || return 1
  tmp="$(mktemp)"
  if curl -fsS -H "Authorization: Bearer $access" \
    "${FOXTRAIL_VAULT_URI%/}/secrets/${name}?api-version=7.4" |
    python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["value"])' >"$tmp" &&
    [[ -s "$tmp" ]]; then
    install -m 0644 "$tmp" "$file"
    rm -f "$tmp"
  else
    rm -f "$tmp"
    return 1
  fi
}

mount_data_disk

if ! command -v git >/dev/null; then
  apt-get update -qq && apt-get install -y -qq git >/dev/null
fi
if [[ ! -d "$repo/.git" ]]; then
  log "cloning the templates at $FOXTRAIL_TEMPLATES_REF"
  git clone --quiet --branch "$FOXTRAIL_TEMPLATES_REF" \
    https://github.com/zweifel-dev/foxtrail-deploy-templates "$repo"
fi

secrets="$repo/compose/secrets"
mkdir -p "$secrets"
until fetch_secret foxtrail-license-key "$secrets/license.key" &&
  fetch_secret foxtrail-github-app-private-key "$secrets/github-app.pem"; do
  log "waiting for foxtrail-license-key and foxtrail-github-app-private-key in Key Vault (terraform output put_secrets)"
  sleep 60
done

args=(--host "$FOXTRAIL_HOST" --github-app-id "$FOXTRAIL_GITHUB_APP_ID" --admin-email "$FOXTRAIL_ADMIN_EMAIL")
if [[ -n "$FOXTRAIL_DATABASE_HOST" ]]; then
  password_file="$(mktemp)"
  until fetch_secret database-admin-password "$password_file"; do
    log "waiting for access to database-admin-password in Key Vault"
    sleep 60
  done
  DATABASE_ADMIN_PASSWORD="$(cat "$password_file")"
  rm -f "$password_file"
  export DATABASE_ADMIN_PASSWORD
  args+=(--database-host "$FOXTRAIL_DATABASE_HOST" --database-admin-user "$FOXTRAIL_DATABASE_ADMIN_USER")
fi

log "running install.sh"
"$repo/generic/docker-vm/install.sh" "${args[@]}"
