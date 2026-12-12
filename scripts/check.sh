#!/usr/bin/env bash
# make check: every static check, in order, stopping at the first failure.
# Needs Docker (every tool runs from its pinned image in tools.versions) and
# network access to pull the images, the Kubernetes JSON schemas and the
# Terraform providers. No AWS account, cluster or GitHub Actions.
#
#   1. public-repository hygiene           scripts/check-public.sh
#   2. version agreement                   scripts/check-versions.sh
#   3. shellcheck                          scripts/*.sh compose/*.sh generic/*/*.sh aws/*/*.sh gcp/*/*.sh azure/*/*.sh
#   4. helm lint --strict and helm template | kubeconform -strict
#      (Helm 3 and 4, every aws/eks/values*.yaml, gcp/gke/values.yaml,
#      azure/aks/values.yaml, generic/kubernetes/
#      values.yaml and test/presets/*.yaml, each schema version), and
#      kubeconform on generic/kubernetes/postgres.yaml
#   5. values schema: publicUrl rules
#   6. render assertions                   scripts/check-render.sh
#   7. terraform fmt; init and validate in every folder with a versions.tf,
#      and test where it has tests/
#   8. docker compose config, with and without each profile, and with the
#      managed-database override generic/docker-vm/install.sh writes;
#      caddy validate
#   9. otelcol-contrib validate on each Collector file

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1
mkdir -p .tmp/kubeconform-cache

scripts/check-public.sh
scripts/check-versions.sh

step "shellcheck"
run_tool SHELLCHECK -x scripts/*.sh compose/*.sh generic/*/*.sh aws/*/*.sh gcp/*/*.sh azure/*/*.sh
echo "  ok: scripts/*.sh compose/*.sh generic/*/*.sh aws/*/*.sh gcp/*/*.sh azure/*/*.sh"

read -r -a schema_versions <<<"$(tool_version K8S_SCHEMA_VERSIONS)"
# GKE's own kinds have no schema in kubeconform's catalog.
skip_kinds=ManagedCertificate,FrontendConfig
for helm in HELM3 HELM4; do
  for values in aws/eks/values*.yaml gcp/gke/values.yaml azure/aks/values.yaml generic/kubernetes/values.yaml test/presets/*.yaml; do
    step "$helm: lint and kubeconform: $values"
    run_tool "$helm" lint --strict charts/foxtrail -f "$values"
    for version in "${schema_versions[@]}"; do
      run_tool "$helm" template foxtrail charts/foxtrail -f "$values" \
        | run_tool KUBECONFORM -strict -summary -cache .tmp/kubeconform-cache \
          -skip "$skip_kinds" -kubernetes-version "$version"
    done
  done
done
for version in "${schema_versions[@]}"; do
  step "kubeconform: aws/eks/storageclass-gp3.yaml generic/kubernetes/postgres.yaml ($version)"
  run_tool KUBECONFORM -strict -summary -cache .tmp/kubeconform-cache \
    -kubernetes-version "$version" aws/eks/storageclass-gp3.yaml generic/kubernetes/postgres.yaml
done

step "values schema: publicUrl"
base=(--set github.appId=1 --set initialAdmin.email=admin@example.com --set ingress.enabled=false)
for helm in HELM3 HELM4; do
  if run_tool "$helm" template t charts/foxtrail "${base[@]}" --set publicUrl=http://foxtrail.example.com >/dev/null 2>&1; then
    fail "$helm accepted publicUrl http://foxtrail.example.com"
  fi
  for url in https://foxtrail.example.com http://localhost:8000; do
    run_tool "$helm" template t charts/foxtrail "${base[@]}" --set publicUrl="$url" >/dev/null \
      || fail "$helm refused publicUrl $url"
  done
  echo "  ok: $helm refuses http://foxtrail.example.com, accepts https://foxtrail.example.com and http://localhost:8000"
done

scripts/check-render.sh

# Every Terraform module and template: each folder with a versions.tf.
# fmt -recursive skips hidden folders such as .terraform.
step "terraform fmt"
run_tool TERRAFORM fmt -check -recursive -diff
echo "  ok"
mapfile -t terraform_dirs < <(find . -name .terraform -prune -o -name versions.tf -exec dirname {} \; | sed 's|^\./||' | sort)
[[ "${#terraform_dirs[@]}" -gt 0 ]] || fail "no Terraform folders (versions.tf) found"
for dir in "${terraform_dirs[@]}"; do
  step "terraform init and validate: $dir"
  (cd "$dir" && run_tool TERRAFORM init -backend=false -input=false >/dev/null && run_tool TERRAFORM validate)
  if [[ -d "$dir/tests" ]]; then
    step "terraform test: $dir"
    (cd "$dir" && run_tool TERRAFORM test)
  fi
done
# aws/ecs-ec2 is aws/ecs-fargate with capacity.tf of its own: the other .tf
# files are the same.
for file in aws/ecs-fargate/*.tf; do
  name="$(basename "$file")"
  [[ "$name" == capacity.tf ]] && continue
  cmp -s "$file" "aws/ecs-ec2/$name" || fail "aws/ecs-ec2/$name differs from aws/ecs-fargate/$name (only capacity.tf may differ)"
done
echo "  ok: aws/ecs-ec2 and aws/ecs-fargate differ only in capacity.tf"

step "docker compose config"
for profile in "" https collector; do
  docker compose -f compose/compose.yaml --env-file compose/.env.example ${profile:+--profile "$profile"} config -q
  echo "  ok: ${profile:-no profile}"
done
# The override install.sh writes for a managed database: no postgres service,
# and the two URLs from .env.
sed -n '/^services:$/,/^YAML$/p' generic/docker-vm/install.sh | sed '$d' >.tmp/managed-db.override.yaml
{
  cat compose/.env.example
  echo 'FOXTRAIL_HOST=foxtrail.acme.example.com'
  echo 'FOXTRAIL_DATABASE_URL=postgresql://foxtrail:x@db.acme.example.com:5432/foxtrail?sslmode=require'
  echo 'DEVLAKE_DATABASE_URL=postgres://foxtrail_devlake:x@db.acme.example.com:5432/foxtrail?sslmode=require&search_path=devlake'
} >.tmp/managed-db.env
services="$(docker compose -f compose/compose.yaml -f .tmp/managed-db.override.yaml --env-file .tmp/managed-db.env \
  --profile https config --services | sort | tr '\n' ' ')"
[[ "$services" == "app caddy devlake zoekt " ]] || fail "managed-database override: services are $services"
rendered="$(docker compose -f compose/compose.yaml -f .tmp/managed-db.override.yaml --env-file .tmp/managed-db.env \
  --profile https config)"
grep -q 'DB_URL: postgres://foxtrail_devlake:x@db.acme.example.com' <<<"$rendered" \
  || fail "managed-database override: DevLake does not use DEVLAKE_DATABASE_URL"
echo "  ok: generic/docker-vm managed-database override"
for tls in acme internal; do
  printf 'FOXTRAIL_HOST=foxtrail.acme.example.com\nFOXTRAIL_TLS=%s\n' "$tls" >.tmp/caddy.env
  (cd compose && TOOL_ENV=../.tmp/caddy.env run_tool CADDY caddy validate --config Caddyfile --adapter caddyfile >../.tmp/caddy.out 2>&1) \
    || { cat .tmp/caddy.out; fail "caddy validate (FOXTRAIL_TLS=$tls)"; }
  echo "  ok: Caddyfile with FOXTRAIL_TLS=$tls"
done

step "otelcol-contrib validate"
cat >.tmp/otelcol.env <<'ENV'
FOXTRAIL_PUBLIC_URL=https://foxtrail.example.com
FOXTRAIL_OTEL_TOKEN=placeholder
DD_API_KEY=placeholder
DD_SITE=datadoghq.com
NEW_RELIC_LICENSE_KEY=placeholder
NEW_RELIC_OTLP_ENDPOINT=https://otlp.nr-data.net
ENV
for file in collector/*.yaml; do
  TOOL_ENV=.tmp/otelcol.env run_tool OTELCOL validate --config="$file" >.tmp/otelcol.out 2>&1 \
    || { cat .tmp/otelcol.out; fail "otelcol-contrib validate $file"; }
  echo "  ok: $file"
done

echo
echo "make check: all checks passed"
