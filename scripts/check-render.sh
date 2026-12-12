#!/usr/bin/env bash
# Render assertions (spec AC-2 to AC-4) on helm template output, with yq:
#   - the kinds and names each example values file renders, and no Secret
#   - Foxtrail's environment: exactly the settings in expected/foxtrail-env.txt
#     for the sign-in mode, plain ones as values, secret ones as secretKeyRef
#     to the values' Secret with the key equal to the variable name, optional
#     only for the optional ones
#   - security contexts on every pod and container
#   - one Foxtrail replica, Recreate strategy for Foxtrail and DevLake

# yq expressions use $ for yq variables, so they are in single quotes.
# shellcheck disable=SC2016
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1

expected_dir="scripts/expected"
out=".tmp/render"
mkdir -p "$out"
failures=0

check_equal() {
  local what="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    echo "  ok: $what"
  else
    echo "  FAIL: $what"
    diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") | sed 's/^/    /' || true
    failures=$((failures + 1))
  fi
}

# Expected env lines ("NAME SOURCE") for a sign-in mode; with_set=1 adds the
# settings that appear only when the values set them.
expected_env() {
  local mode="$1" with_set="$2"
  grep -vE '^(#|$)' "$expected_dir/foxtrail-env.txt" | while read -r name source when; do
    if [[ "$when" == "all" || "$when" == "$mode" || ("$when" == "set" && "$with_set" == 1) ]]; then
      echo "$name $source"
    fi
  done | sort
}

# Actual env lines of the rendered foxtrail container.
actual_env() {
  run_tool YQ -N '
    select(.kind == "Deployment" and .metadata.labels."app.kubernetes.io/component" == "foxtrail")
    | .spec.template.spec.containers[] | select(.name == "foxtrail") | .env[]
    | .name + " " + (
        if has("value") then "value"
        else (if .valueFrom.secretKeyRef.optional == true then "optional-secret" else "secret" end)
        end)' "$1" | sort
}

check_env() {
  local file="$1" mode="$2" with_set="$3" secret_name="$4"
  check_equal "Foxtrail environment ($mode${with_set:+, optional values set})" \
    "$(expected_env "$mode" "${with_set:-0}")" "$(actual_env "$file")"
  local bad_refs
  bad_refs="$(run_tool YQ -N "
    select(.kind == \"Deployment\" and .metadata.labels.\"app.kubernetes.io/component\" == \"foxtrail\")
    | .spec.template.spec.containers[] | select(.name == \"foxtrail\") | .env[]
    | select(has(\"valueFrom\"))
    | select(.valueFrom.secretKeyRef.key != .name or .valueFrom.secretKeyRef.name != \"$secret_name\")
    | .name" "$file")"
  check_equal "every secret setting reads key NAME from Secret $secret_name" "" "$bad_refs"
}

check_security() {
  local file="$1" problems
  # Pod-level rules, then container rules. (yq compares $variable.paths
  # unreliably, so variables hold only names and the pod's uid.)
  problems="$(run_tool YQ -N '
    select(.kind == "Deployment")
    | (
        (select(.spec.template.spec.automountServiceAccountToken != false) | .metadata.name + ": service account token mounted"),
        (select(.spec.template.spec.securityContext.runAsNonRoot != true) | .metadata.name + ": runAsNonRoot not set"),
        (select(.spec.template.spec.securityContext.seccompProfile.type != "RuntimeDefault") | .metadata.name + ": pod seccomp not RuntimeDefault")
      )' "$file")
$(run_tool YQ -N '
    select(.kind == "Deployment")
    | .metadata.name as $n
    | (.spec.template.spec.securityContext.runAsUser) as $pod_uid
    | .spec.template.spec.containers[]
    | (
        (select(.securityContext.allowPrivilegeEscalation != false) | $n + "/" + .name + ": privilege escalation allowed"),
        (select(((.securityContext.capabilities.drop // []) | join(",")) != "ALL") | $n + "/" + .name + ": capabilities not all dropped"),
        (select(.securityContext.seccompProfile.type != "RuntimeDefault") | $n + "/" + .name + ": seccomp not RuntimeDefault"),
        (select(.name != "devlake" and (.securityContext.runAsUser // $pod_uid) != 1000) | $n + "/" + .name + ": not uid 1000"),
        (select(.name == "devlake" and (.securityContext.runAsUser // $pod_uid) != 1010) | $n + "/" + .name + ": not the image user 1010")
      )' "$file")"
  # Drop the empty line left when the first query finds nothing.
  problems="$(grep -v '^$' <<<"$problems" || true)"
  check_equal "security contexts" "" "$problems"
}

check_strategy() {
  local file="$1"
  check_equal "Foxtrail: 1 replica, Recreate" "1 Recreate" "$(run_tool YQ -N '
    select(.kind == "Deployment" and .metadata.labels."app.kubernetes.io/component" == "foxtrail")
    | (.spec.replicas | tostring) + " " + .spec.strategy.type' "$file")"
  check_equal "DevLake: 1 replica, Recreate" "1 Recreate" "$(run_tool YQ -N '
    select(.kind == "Deployment" and .metadata.labels."app.kubernetes.io/component" == "devlake")
    | (.spec.replicas | tostring) + " " + .spec.strategy.type' "$file")"
  check_equal "zoekt listens on 127.0.0.1:6070" "127.0.0.1:6070" "$(run_tool YQ -N '
    select(.kind == "Deployment") | .spec.template.spec.containers[] | select(.name == "zoekt")
    | .args as $a | $a | to_entries | .[] | select(.value == "-listen") | $a[.key + 1]' "$file")"
}

for values in aws/eks/values*.yaml; do
  name="$(basename "$values" .yaml)"
  rendered="$out/$name.yaml"
  step "render assertions: $values"
  run_tool HELM4 template foxtrail charts/foxtrail -f "$values" >"$rendered"
  check_equal "kinds" "$(cat "$expected_dir/kinds-$name.txt")" \
    "$(run_tool YQ -N 'select(.kind != null) | .kind + "/" + .metadata.name' "$rendered" | sort)"
  mode="$(run_tool YQ -N '.auth.mode // "password"' "$values")"
  secret_name="$(run_tool YQ -N '.secrets.name // "foxtrail"' "$values")"
  check_env "$rendered" "$mode" "" "$secret_name"
  check_security "$rendered"
  check_strategy "$rendered"
done

step "render assertions: every optional value set"
rendered="$out/optional-set.yaml"
run_tool HELM4 template foxtrail charts/foxtrail -f aws/eks/values.yaml \
  --set model.baseUrl=https://models.example.com --set model.id=example-model \
  --set alternateHost=foxtrail.acme-cdn.example.com \
  --set delivery.collectCron='0 */3 * * *' --set delivery.syncMinutes=30 \
  --set usageRetentionDays=500 --set productsEnabled=true --set aiAttributionEnabled=false \
  >"$rendered"
check_env "$rendered" password 1 foxtrail

step "render assertions: collector.config picks the matching file"
for config in foxtrail datadog newrelic; do
  case "$config" in
    foxtrail) file=collector/foxtrail.yaml ;;
    *) file="collector/foxtrail-$config.yaml" ;;
  esac
  rendered="$out/collector-$config.yaml"
  run_tool HELM4 template foxtrail charts/foxtrail -f aws/eks/values-collector.yaml \
    --set collector.config="$config" >"$rendered"
  # yq prints the string with one newline added; head drops it.
  check_equal "ConfigMap for $config equals $file" "$(sha256sum <"$file" | cut -d' ' -f1)" \
    "$(run_tool YQ -N 'select(.kind == "ConfigMap") | .data."config.yaml"' "$rendered" | head -c -1 | sha256sum | cut -d' ' -f1)"
done

step "render assertions: size sets requests, limits and /data; values override part by part"
size_line() {
  run_tool YQ -N '
    (select(.kind == "Deployment") | .spec.template.spec.containers[]
      | select(.name == "foxtrail" or .name == "zoekt" or .name == "devlake")
      | .name + "=" + .resources.requests.cpu + "/" + .resources.requests.memory + "/" + .resources.limits.memory),
    (select(.kind == "PersistentVolumeClaim") | "data=" + .spec.resources.requests.storage)' "$1" \
    | sort | tr '\n' ' ' | sed 's/ $//'
}
for size in small medium large; do
  rendered="$out/size-$size.yaml"
  run_tool HELM4 template foxtrail charts/foxtrail -f generic/kubernetes/values.yaml --set size="$size" >"$rendered"
  case "$size" in
    small) want="data=100Gi devlake=500m/1Gi/4Gi foxtrail=1/4Gi/16Gi zoekt=250m/1Gi/4Gi" ;;
    medium) want="data=250Gi devlake=1/4Gi/8Gi foxtrail=3/12Gi/24Gi zoekt=1/4Gi/8Gi" ;;
    large) want="data=500Gi devlake=2/8Gi/16Gi foxtrail=6/24Gi/48Gi zoekt=2/8Gi/16Gi" ;;
  esac
  check_equal "size $size" "$want" "$(size_line "$rendered")"
done
rendered="$out/size-override.yaml"
run_tool HELM4 template foxtrail charts/foxtrail -f generic/kubernetes/values.yaml --set size=medium \
  --set resources.foxtrail.limits.memory=32Gi --set persistence.size=400Gi >"$rendered"
check_equal "size medium with foxtrail limit and /data overridden" \
  "data=400Gi devlake=1/4Gi/8Gi foxtrail=3/12Gi/32Gi zoekt=1/4Gi/8Gi" "$(size_line "$rendered")"

step "render assertions: ingress presets"
ingress_line() {
  run_tool YQ -N '
    select(.kind == "Ingress")
    | "class=" + (.spec.ingressClassName // "-")
      + " annotation-class=" + (.metadata.annotations."kubernetes.io/ingress.class" // "-")
      + " tls=" + (.spec.tls[0].secretName // "-")
      + " cert=" + (.metadata.annotations."networking.gke.io/managed-certificates"
          // .metadata.annotations."kubernetes.azure.com/tls-cert-keyvault-uri"
          // .metadata.annotations."alb.ingress.kubernetes.io/certificate-arn" // "-")' "$1"
}
for values in test/presets/*.yaml generic/kubernetes/values.yaml; do
  name="$(basename "$values" .yaml)"
  rendered="$out/preset-$name.yaml"
  run_tool HELM4 template foxtrail charts/foxtrail -f "$values" >"$rendered"
  case "$name" in
    gke-external) want="class=- annotation-class=gce tls=- cert=foxtrail" ;;
    gke-internal) want="class=- annotation-class=gce-internal tls=foxtrail-tls cert=-" ;;
    azure-app-routing) want="class=webapprouting.kubernetes.azure.com annotation-class=- tls=keyvault-foxtrail cert=https://acme-foxtrail.vault.azure.net/certificates/foxtrail" ;;
    aws-classname-alb) want="class=alb annotation-class=- tls=- cert=arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f" ;;
    values) want="class=nginx annotation-class=- tls=foxtrail-tls cert=-" ;;
  esac
  check_equal "ingress: $values" "$want" "$(ingress_line "$rendered")"
done
# aws/eks/values.yaml, rendered by the first loop above: preset aws-alb.
check_equal "ingress: aws/eks/values.yaml (preset aws-alb)" \
  "class=alb annotation-class=- tls=- cert=arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f" \
  "$(ingress_line "$out/values.yaml")"
check_equal "gke-external: ManagedCertificate and FrontendConfig, NEG on the Service" \
  "FrontendConfig/foxtrail ManagedCertificate/foxtrail Service/foxtrail:{\"ingress\": true}" \
  "$(run_tool YQ -N 'select(.kind == "ManagedCertificate" or .kind == "FrontendConfig" or (.kind == "Service" and .metadata.name == "foxtrail"))
      | .kind + "/" + .metadata.name + (select(.kind == "Service") | ":" + .metadata.annotations."cloud.google.com/neg" // "")' \
      "$out/preset-gke-external.yaml" | sort | tr '\n' ' ' | sed 's/ $//')"

step "render assertions: databaseInit"
check_equal "databaseInit on: init container and the create.sql ConfigMap" \
  "ConfigMap/foxtrail-database-init init:database-init" \
  "$(run_tool YQ -N '(select(.kind == "ConfigMap") | "ConfigMap/" + .metadata.name),
      (select(.kind == "Deployment" and .metadata.name == "foxtrail") | .spec.template.spec.initContainers[] | "init:" + .name)' \
      "$out/preset-gke-internal.yaml" | sort | tr '\n' ' ' | sed 's/ $//')"
check_equal "databaseInit: the ConfigMap holds database/create.sql" \
  "$(sha256sum <database/create.sql | cut -d' ' -f1)" \
  "$(run_tool YQ -N 'select(.kind == "ConfigMap") | .data."create.sql"' "$out/preset-gke-internal.yaml" | sha256sum | cut -d' ' -f1)"
check_equal "databaseInit off: no init container" "" \
  "$(run_tool YQ -N 'select(.kind == "Deployment" and .metadata.name == "foxtrail") | .spec.template.spec.initContainers[]?.name' \
      "$out/preset-gke-external.yaml")"

if [[ "$failures" -gt 0 ]]; then
  fail "render assertions: $failures failed"
fi
echo
echo "render assertions: all passed"
