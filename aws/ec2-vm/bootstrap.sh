#!/usr/bin/env bash
# foxtrail-bootstrap: brings up Foxtrail on this VM. cloud-init installs it
# as /usr/local/sbin/foxtrail-bootstrap and foxtrail-bootstrap.service runs
# it at every boot (again after a minute if it fails). Settings come from
# /etc/foxtrail/bootstrap.env, which Terraform wrote. Each run:
#
#   1. formats the data disk the first time and mounts it at /var/lib/docker,
#      before Docker is installed, so every Docker volume lives on it
#   2. installs the AWS CLI
#   3. clones foxtrail-deploy-templates at the release tag into /opt/foxtrail,
#      if it is not there yet
#   4. waits until the license key and the GitHub App key have a value in
#      AWS Secrets Manager, and writes them to /opt/foxtrail/compose/secrets
#   5. runs generic/docker-vm/install.sh, which is safe to run again
#
# Read its log with: journalctl -u foxtrail-bootstrap

set -euo pipefail

# shellcheck source=/dev/null
. /etc/foxtrail/bootstrap.env
export PATH="$PATH:/snap/bin"

repo=/opt/foxtrail
mount_point=/var/lib/docker

log() {
  echo "foxtrail-bootstrap: $*"
}

mount_data_disk() {
  # The first time: find the new volume, format it, and add it to fstab by
  # its file system's id. Later boots mount what fstab names, so a volume
  # restored from a snapshot works too.
  if ! grep -q " $mount_point ext4 " /etc/fstab; then
    # On Nitro instances an EBS volume shows up as NVMe, named after its id.
    local device="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${DATA_VOLUME_ID//-/}"
    local tries=0 uuid
    until [[ -b "$device" ]]; do
      tries=$((tries + 1))
      [[ "$tries" -le 60 ]] || {
        log "the data disk $DATA_VOLUME_ID is not attached after 10 minutes"
        exit 1
      }
      log "waiting for the data disk $DATA_VOLUME_ID"
      sleep 10
    done
    # A new volume has no file system; one made from a snapshot keeps its own.
    if ! blkid "$device" >/dev/null 2>&1; then
      log "formatting the data disk"
      mkfs.ext4 -q -L foxtrail-data "$device"
    fi
    uuid="$(blkid -s UUID -o value "$device")"
    echo "UUID=$uuid $mount_point ext4 defaults,nofail,x-systemd.device-timeout=5min 0 2" >>/etc/fstab
    systemctl daemon-reload
  fi
  mkdir -p "$mount_point"
  mountpoint -q "$mount_point" || mount "$mount_point"
  # Grows the file system after data_volume_gb was raised.
  resize2fs "$(findmnt -n -o SOURCE "$mount_point")" >/dev/null 2>&1 || true
}

install_aws_cli() {
  command -v aws >/dev/null && return
  log "installing the AWS CLI"
  snap wait system seed.loaded
  snap install aws-cli --classic
}

clone_templates() {
  [[ -d "$repo/.git" ]] && return
  command -v git >/dev/null || {
    apt-get update -qq
    apt-get install -y -qq git
  }
  log "cloning foxtrail-deploy-templates $TEMPLATES_REF into $repo"
  rm -rf "$repo.tmp"
  git clone --quiet --branch "$TEMPLATES_REF" https://github.com/zweifel-dev/foxtrail-deploy-templates "$repo.tmp"
  mv "$repo.tmp" "$repo"
}

# Prints a secret's value; fails while it has none.
secret_value() {
  aws secretsmanager get-secret-value --region "$AWS_REGION" --secret-id "$1" \
    --query SecretString --output text
}

fetch_secrets() {
  local license app_key
  until license="$(secret_value "$LICENSE_KEY_SECRET")" && [[ -n "$license" ]] \
    && app_key="$(secret_value "$GITHUB_APP_KEY_SECRET")" && [[ -n "$app_key" ]]; do
    log "waiting for the license key and the GitHub App key in Secrets Manager (terraform output put_secrets); next try in 60 seconds"
    sleep 60
  done
  (
    umask 077
    printf '%s\n' "$license" >"$repo/compose/secrets/license.key"
    printf '%s\n' "$app_key" >"$repo/compose/secrets/github-app.pem"
  )
  log "the license key and the GitHub App key are in $repo/compose/secrets"
}

run_install() {
  local args=(--host "$FOXTRAIL_HOST" --github-app-id "$GITHUB_APP_ID" --admin-email "$ADMIN_EMAIL" --tls "$FOXTRAIL_TLS")
  if [[ -n "$DATABASE_HOST" ]]; then
    DATABASE_ADMIN_PASSWORD="$(secret_value "$DATABASE_ADMIN_SECRET")"
    export DATABASE_ADMIN_PASSWORD
    args+=(--database-host "$DATABASE_HOST" --database-admin-user "$DATABASE_ADMIN_USER")
  fi
  "$repo/generic/docker-vm/install.sh" "${args[@]}"
}

mount_data_disk
install_aws_cli
clone_templates
fetch_secrets
run_install
