#!/usr/bin/env bash
# make smoke-compose (spec AC-8): builds the Foxtrail image from a checkout,
# runs the Compose trial on localhost, checks it, and removes it again.
#
#   FOXTRAIL_SRC          the Foxtrail checkout (default ../foxtrail), with its
#                         zoekt submodule initialised
#   SMOKE_IMAGE           use this image instead of building one
#   SMOKE_LICENSE_KEY_FILE a license key the image accepts. Without one,
#                         Foxtrail starts in its "License needed" state, which
#                         the checks below do not depend on.
#   SMOKE_PORT            the host port for Foxtrail (default 8000)
#
# The trial runs as Compose project foxtrail-smoke with generated secrets
# under .tmp/smoke-compose; it never touches compose/.env or compose/secrets/.

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1

port="${SMOKE_PORT:-8000}"
work="$REPO_ROOT/.tmp/smoke-compose"
project=foxtrail-smoke
rm -rf "$work"
mkdir -p "$work/secrets"

if [[ -n "${SMOKE_IMAGE:-}" ]]; then
  image="$SMOKE_IMAGE"
else
  src="${FOXTRAIL_SRC:-../foxtrail}"
  [[ -f "$src/Dockerfile" ]] || fail "no Foxtrail checkout at $src (set FOXTRAIL_SRC)"
  [[ -f "$src/zoekt/go.mod" ]] || fail "$src/zoekt is empty: run git -C $src submodule update --init"
  image=foxtrail:smoke
  step "build $image from $src"
  docker build -t "$image" "$src"
fi

random() { openssl rand -hex 24; }
cat >"$work/.env" <<ENV
FOXTRAIL_IMAGE=${image%:*}
FOXTRAIL_VERSION=${image##*:}
FOXTRAIL_PUBLIC_URL=http://localhost:$port
FOXTRAIL_HOST_PORT=$port
POSTGRES_PASSWORD=$(random)
FOXTRAIL_DB_PASSWORD=$(random)
DEVLAKE_DB_PASSWORD=$(random)
FOXTRAIL_SESSION_SECRET=$(random)
FOXTRAIL_GITHUB_APP_ID=1
FOXTRAIL_INITIAL_ADMIN_EMAIL=admin@example.com
FOXTRAIL_INITIAL_ADMIN_PASSWORD=$(random)
DEVLAKE_ENCRYPTION_SECRET=$(openssl rand -hex 64)
ENV
# Foxtrail's documented placeholder for running without a GitHub App.
echo "not-configured" >"$work/secrets/github-app.pem"
if [[ -n "${SMOKE_LICENSE_KEY_FILE:-}" ]]; then
  cp "$SMOKE_LICENSE_KEY_FILE" "$work/secrets/license.key"
else
  echo "none" >"$work/secrets/license.key"
  echo "No SMOKE_LICENSE_KEY_FILE: Foxtrail will start without a valid license key."
fi
chmod 644 "$work/secrets/"*
cat >"$work/override.yaml" <<YAML
secrets:
  github_app_private_key:
    file: $work/secrets/github-app.pem
  foxtrail_license_key:
    file: $work/secrets/license.key
YAML

compose() {
  docker compose -p "$project" --env-file "$work/.env" \
    -f compose/compose.yaml -f "$work/override.yaml" "$@"
}

cleanup() {
  step "tear down"
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  if [[ -n "$(docker ps -aq --filter "label=com.docker.compose.project=$project")" ]] \
    || [[ -n "$(docker volume ls -q --filter "label=com.docker.compose.project=$project")" ]]; then
    echo "  FAIL: containers or volumes of $project are left"
    exit 1
  fi
  echo "  ok: nothing left"
}
trap cleanup EXIT

step "docker compose up --wait (up to 10 minutes)"
if ! compose up -d --wait --wait-timeout 600; then
  compose ps
  compose logs --tail 80
  fail "the trial did not become healthy"
fi
compose ps

step "checks"
health="$(curl -fsS "http://localhost:$port/healthz")"
[[ "$health" == '{"status":"ok"}' ]] || fail "/healthz answered $health"
echo "  ok: /healthz answers $health"

status="$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$port/login")"
[[ "$status" == 200 ]] || fail "the sign-in page answered $status"
echo "  ok: the sign-in page answers 200"

compose exec -T app wget -q -O - http://devlake:8080/version >/dev/null \
  || fail "DevLake's /version does not answer from inside the app container"
echo "  ok: DevLake answers http://devlake:8080/version inside the network"
# compose port prints ":0" (or nothing) for a port that is not published.
published() {
  local address
  address="$(compose port "$1" "$2" 2>/dev/null || true)"
  [[ -n "$address" && "$address" != ":0" ]]
}
if published devlake 8080; then
  fail "DevLake is published on the host"
fi
echo "  ok: DevLake is not published on the host"
if published zoekt 6070; then
  fail "zoekt is published on the host"
fi
echo "  ok: zoekt is not published on the host"

step "synthetic tiny load, indexed, then zoekt lists it"
compose exec -T app foxtrail synthetic load --profile tiny --schema devlake_fixture --index --yes
listed="$(compose exec -T zoekt wget -q -O - --header 'Content-Type: application/json' \
  --post-data '{"Q":"r:","Opts":{"Field":0}}' http://127.0.0.1:6070/api/list)"
count="$(grep -o '"Name":"[^"/]*/[^"]*"' <<<"$listed" | sort -u | wc -l)"
[[ "$count" -gt 0 ]] || fail "zoekt lists no repositories: $listed"
echo "  ok: zoekt lists $count repositories, from shards Foxtrail wrote to the shared volume:"
grep -o '"Name":"[^"/]*/[^"]*"' <<<"$listed" | sort -u | sed 's/^/    /'

echo
echo "smoke-compose: all checks passed"
