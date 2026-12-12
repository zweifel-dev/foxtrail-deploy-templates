#!/usr/bin/env bash
# make smoke-kind (spec AC-9): installs the chart in a kind cluster with the
# Foxtrail image built from a checkout, checks it, and deletes the cluster.
# Linux amd64 (on Windows, run it in WSL 2 with Docker Desktop).
#
#   FOXTRAIL_SRC          the Foxtrail checkout (default ../foxtrail)
#   SMOKE_IMAGE           use this image (already built) instead of building
#   SMOKE_LICENSE_KEY_FILE a license key the image accepts (optional)
#   SMOKE_LIVENESS_PATH   the liveness and startup path (default /livez). An
#                         image without /livez (before LIC-1) needs /healthz.
#   SMOKE_PORT            local port for kubectl port-forward (default 8000)
#
# kind and kubectl are downloaded to .tmp/bin and checked against the
# SHA-256 sums in tools.versions.

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1

cluster=foxtrail-smoke
namespace=foxtrail
port="${SMOKE_PORT:-8000}"
work="$REPO_ROOT/.tmp/smoke-kind"
bin="$REPO_ROOT/.tmp/bin"
mkdir -p "$work" "$bin"

[[ "$(uname -s)-$(uname -m)" == "Linux-x86_64" ]] || fail "smoke-kind runs on Linux amd64 (on Windows: WSL 2)"

download() {
  local name="$1" url="$2" sum="$3" target="$bin/$1"
  if [[ ! -x "$target" ]] || ! echo "$sum  $target" | sha256sum -c --status; then
    echo "downloading $name"
    curl -fsSL -o "$target" "$url"
    echo "$sum  $target" | sha256sum -c --status || fail "$name: SHA-256 does not match tools.versions"
    chmod +x "$target"
  fi
}
download kind "https://github.com/kubernetes-sigs/kind/releases/download/$(tool_version KIND_VERSION)/kind-linux-amd64" "$(tool_version KIND_SHA256)"
download kubectl "https://dl.k8s.io/release/$(tool_version KUBECTL_VERSION)/bin/linux/amd64/kubectl" "$(tool_version KUBECTL_SHA256)"
kind="$bin/kind"
export KUBECONFIG="$work/kubeconfig"
kubectl() { "$bin/kubectl" -n "$namespace" "$@"; }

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

cleanup() {
  step "delete the kind cluster"
  "$kind" delete cluster --name "$cluster" >/dev/null 2>&1 || true
  [[ -n "${forward_pid:-}" ]] && kill "$forward_pid" 2>/dev/null || true
}
trap cleanup EXIT

step "create the kind cluster ($(tool_version KIND_NODE))"
"$kind" delete cluster --name "$cluster" >/dev/null 2>&1 || true
"$kind" create cluster --name "$cluster" --image "$(tool_version KIND_NODE)" --wait 180s --kubeconfig "$KUBECONFIG"
# kind load docker-image imports every platform of a multi-platform image,
# which fails ("content digest ... not found") with Docker Desktop's
# containerd image store, where a pull keeps only the local platform. Save
# the amd64 image to an archive and load that instead.
load_image() {
  docker save --platform linux/amd64 -o "$work/image.tar" "$1"
  "$kind" load image-archive "$work/image.tar" --name "$cluster"
  rm -f "$work/image.tar"
}
for pinned in "$image" "$(tool_version POSTGRES)" "$(tool_version DEVLAKE)"; do
  docker image inspect "$pinned" >/dev/null 2>&1 || docker pull "$pinned"
  load_image "$pinned"
done
if [[ "$image" != "foxtrail:smoke" ]]; then
  docker tag "$image" foxtrail:smoke
  load_image foxtrail:smoke
fi

step "test database and Secrets"
"$bin/kubectl" create namespace "$namespace"
random() { openssl rand -hex 24; }
db_password="$(random)"
devlake_password="$(random)"
kubectl create secret generic postgres-test \
  --from-literal=POSTGRES_PASSWORD="$(random)" \
  --from-literal=FOXTRAIL_DB_PASSWORD="$db_password" \
  --from-literal=DEVLAKE_DB_PASSWORD="$devlake_password"
kubectl create configmap foxtrail-db-init \
  --from-file=create.sql=database/create.sql --from-file=10-create.sh=compose/10-create.sh
kubectl apply -f test/kind/postgres.yaml
kubectl rollout status deploy/postgres --timeout=180s

license_key="none"
if [[ -n "${SMOKE_LICENSE_KEY_FILE:-}" ]]; then
  license_key="$(cat "$SMOKE_LICENSE_KEY_FILE")"
fi
kubectl create secret generic foxtrail \
  --from-literal=FOXTRAIL_DATABASE_URL="postgresql://foxtrail:$db_password@postgres:5432/foxtrail" \
  --from-literal=FOXTRAIL_SESSION_SECRET="$(random)" \
  --from-literal=FOXTRAIL_LICENSE_KEY="$license_key" \
  --from-literal=FOXTRAIL_GITHUB_APP_PRIVATE_KEY=not-configured \
  --from-literal=FOXTRAIL_INITIAL_ADMIN_PASSWORD="$(random)"
kubectl create secret generic foxtrail-devlake \
  --from-literal=DB_URL="postgres://foxtrail_devlake:$devlake_password@postgres:5432/foxtrail?sslmode=disable&search_path=devlake" \
  --from-literal=ENCRYPTION_SECRET="$(openssl rand -hex 64)"

# Helm runs in its container on the kind network, with the cluster's
# internal address.
"$kind" get kubeconfig --internal --name "$cluster" >"$work/kubeconfig-internal"
echo "KUBECONFIG=/work/.tmp/smoke-kind/kubeconfig-internal" >"$work/helm.env"
helm() { TOOL_NETWORK=kind TOOL_ENV="$work/helm.env" run_tool HELM4 "$@"; }

liveness="${SMOKE_LIVENESS_PATH:-/livez}"
step "helm install (liveness path $liveness)"
helm install foxtrail charts/foxtrail -n "$namespace" -f test/kind/values.yaml \
  --set probes.livenessPath="$liveness" --wait --timeout 15m \
  || { kubectl get pods; kubectl describe pods | tail -60; kubectl logs deploy/foxtrail -c foxtrail --tail 80 || true; fail "install did not become ready"; }

step "checks"
kubectl wait --for=condition=Available deploy/foxtrail deploy/foxtrail-devlake --timeout=60s
echo "  ok: the Foxtrail and DevLake pods are ready"
echo "  DevLake runs as: $(kubectl exec deploy/foxtrail-devlake -- id)"

kubectl port-forward svc/foxtrail "$port:8000" >"$work/port-forward.log" 2>&1 &
forward_pid=$!
for _ in $(seq 1 30); do
  curl -fsS "http://localhost:$port/healthz" >/dev/null 2>&1 && break
  sleep 1
done
health="$(curl -fsS "http://localhost:$port/healthz")"
[[ "$health" == '{"status":"ok"}' ]] || fail "/healthz answered $health"
echo "  ok: /healthz through port-forward answers $health"
kill "$forward_pid" 2>/dev/null || true
forward_pid=""

list_repos() {
  kubectl exec deploy/foxtrail -c zoekt -- wget -q -O - --header 'Content-Type: application/json' \
    --post-data '{"Q":"r:","Opts":{"Field":0}}' http://127.0.0.1:6070/api/list \
    | grep -o '"Name":"[^"/]*/[^"]*"' | sort -u | wc -l
}
kubectl exec deploy/foxtrail -c foxtrail -- foxtrail synthetic load --profile tiny --schema devlake_fixture --index --yes
before_count="$(list_repos)"
[[ "$before_count" -gt 0 ]] || fail "zoekt lists no repositories after the synthetic load"
echo "  ok: zoekt lists $before_count repositories"

pod_before="$(kubectl get pods -l app.kubernetes.io/component=foxtrail -o jsonpath='{.items[0].metadata.name}')"
pvc_before="$(kubectl get pvc foxtrail -o jsonpath='{.metadata.uid}')"

step "helm upgrade with a changed pod annotation"
helm upgrade foxtrail charts/foxtrail -n "$namespace" -f test/kind/values.yaml \
  --set probes.livenessPath="$liveness" --set-string podAnnotations.smoke="$(date +%s)" --wait --timeout 15m
pod_after="$(kubectl get pods -l app.kubernetes.io/component=foxtrail --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')"
pvc_after="$(kubectl get pvc foxtrail -o jsonpath='{.metadata.uid}')"
[[ "$pod_after" != "$pod_before" ]] || fail "the pod was not replaced"
echo "  ok: the pod was replaced ($pod_before -> $pod_after)"
[[ "$pvc_after" == "$pvc_before" ]] || fail "the PersistentVolumeClaim changed"
echo "  ok: the PersistentVolumeClaim was kept"
after_count=0
for _ in $(seq 1 30); do
  after_count="$(list_repos || echo 0)"
  [[ "$after_count" -gt 0 ]] && break
  sleep 2
done
[[ "$after_count" == "$before_count" ]] || fail "zoekt lists $after_count repositories after the upgrade, $before_count before"
echo "  ok: zoekt still lists $after_count repositories after the upgrade"

echo
echo "smoke-kind: all checks passed"
