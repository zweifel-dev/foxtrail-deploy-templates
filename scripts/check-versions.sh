#!/usr/bin/env bash
# Version agreement (spec FR-28):
#   - the Foxtrail image tag: the chart's appVersion, the ECS module's
#     image_tag default and the Compose file's FOXTRAIL_VERSION default (and
#     .env.example) are the same
#   - DevLake, Collector, PostgreSQL and Caddy images: tools.versions, the
#     chart's values.yaml, the ECS module (modules/aws-ecs) and compose.yaml
#     name the same tags
#   - charts/foxtrail/files/collector/ is an exact copy of collector/, and
#     charts/foxtrail/files/database/create.sql of database/create.sql

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1

failures=0
same() {
  local what="$1"
  shift
  local first="$1" value ok=1
  for value in "$@"; do
    [[ "$value" == "$first" ]] || ok=0
  done
  if [[ "$ok" == 1 && -n "$first" ]]; then
    echo "  ok: $what: $first"
  else
    echo "  FAIL: $what differ: $*"
    failures=$((failures + 1))
  fi
}

# The default of a Terraform variable: the first default = "..." after its
# variable "<name>" line.
tf_default() {
  awk -v name="$1" '
    $0 ~ "^variable \"" name "\"" { inside = 1 }
    inside && /^ *default *= *"/ { sub(/^ *default *= *"/, ""); sub(/".*$/, ""); print; exit }
  ' modules/aws-ecs/variables.tf
}

# A top-level image block's repository:tag in the chart's values.yaml.
values_image() {
  awk -v section="$1" '
    $0 ~ "^" section ":" { inside = 1; next }
    inside && /^[^ #]/ { exit }
    inside && /^    repository:/ { repo = $2 }
    inside && /^    tag:/ { tag = $2; gsub(/"/, "", tag) }
    END { print repo ":" tag }
  ' charts/foxtrail/values.yaml
}

compose_image() {
  grep -E "^ +image: $1" compose/compose.yaml | head -n 1 | awk '{print $2}'
}

step "version agreement"

app_version="$(sed -nE 's/^appVersion: *"?([^"]+)"?$/\1/p' charts/foxtrail/Chart.yaml)"
mapfile -t compose_versions < <(grep -oE '\$\{FOXTRAIL_VERSION:-[^}]+\}' compose/compose.yaml | sed -E 's/.*:-(.*)\}/\1/' | sort -u)
env_version="$(sed -nE 's/^FOXTRAIL_VERSION=(.*)$/\1/p' compose/.env.example)"
if [[ "${#compose_versions[@]}" -ne 1 ]]; then
  echo "  FAIL: compose.yaml has ${#compose_versions[@]} different FOXTRAIL_VERSION defaults: ${compose_versions[*]}"
  failures=$((failures + 1))
fi
same "Foxtrail image tag (Chart appVersion, ECS image_tag, compose.yaml, .env.example)" \
  "$app_version" "$(tf_default image_tag)" "${compose_versions[0]:-}" "$env_version"

same "DevLake image (tools.versions, values.yaml, ECS, compose.yaml)" \
  "$(tool_version DEVLAKE)" "$(values_image devlake)" "$(tf_default devlake_image)" "$(compose_image apache/devlake)"

same "Collector image (tools.versions, values.yaml, ECS, compose.yaml)" \
  "$(tool_version OTELCOL)" "$(values_image collector)" "$(tf_default collector_image)" "$(compose_image otel/opentelemetry-collector-contrib)"

same "PostgreSQL image (tools.versions, compose.yaml, ECS database_init_image)" \
  "$(tool_version POSTGRES)" "$(compose_image postgres)" "$(tf_default database_init_image)"
same "Caddy image (tools.versions, compose.yaml)" "$(tool_version CADDY)" "$(compose_image caddy)"

if diff -r collector charts/foxtrail/files/collector >/dev/null; then
  echo "  ok: charts/foxtrail/files/collector/ equals collector/"
else
  echo "  FAIL: charts/foxtrail/files/collector/ differs from collector/ (copy the files again)"
  diff -r collector charts/foxtrail/files/collector | sed 's/^/    /' | head -n 20 || true
  failures=$((failures + 1))
fi

if cmp -s database/create.sql charts/foxtrail/files/database/create.sql; then
  echo "  ok: charts/foxtrail/files/database/create.sql equals database/create.sql"
else
  echo "  FAIL: charts/foxtrail/files/database/create.sql differs from database/create.sql (copy it again)"
  failures=$((failures + 1))
fi

if [[ "$failures" -gt 0 ]]; then
  fail "version agreement: $failures failed"
fi
