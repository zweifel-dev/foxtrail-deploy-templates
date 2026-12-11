#!/usr/bin/env bash
# Shared helpers for the check and smoke scripts. Source it; do not run it.
#
#   tool_version NAME     prints the value of NAME in tools.versions
#   run_tool NAME ARGS    runs the pinned image NAME with ARGS, the repository
#                         mounted at /work and the current folder as working
#                         folder, as the calling user. Standard input is passed
#                         through, so it works in a pipe.
#
# LOCAL_<NAME>=/path/to/binary runs that binary instead of the image, for a
# machine that cannot pull the image. TOOL_ENV (a file of NAME=value lines)
# and TOOL_NETWORK (a Docker network) are passed to the container.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

tool_version() {
  local name="$1" line
  line="$(grep -E "^${name}=" "$REPO_ROOT/tools.versions" | tail -n 1 || true)"
  if [[ -z "$line" ]]; then
    echo "tools.versions has no ${name}" >&2
    return 1
  fi
  printf '%s\n' "${line#*=}"
}

run_tool() {
  local name="$1"
  shift
  local override="LOCAL_${name}"
  if [[ -n "${!override:-}" ]]; then
    "${!override}" "$@"
    return
  fi
  if [[ "$PWD" != "$REPO_ROOT" && "$PWD" != "$REPO_ROOT"/* ]]; then
    echo "run_tool must be called from inside the repository ($REPO_ROOT)" >&2
    return 1
  fi
  local image workdir
  image="$(tool_version "$name")"
  workdir="/work${PWD#"$REPO_ROOT"}"
  # TOOL_ENV names a file of NAME=value lines passed to the container;
  # TOOL_NETWORK a Docker network to attach it to.
  local extra=()
  if [[ -n "${TOOL_ENV:-}" ]]; then
    extra+=(--env-file "$TOOL_ENV")
  fi
  if [[ -n "${TOOL_NETWORK:-}" ]]; then
    extra+=(--network "$TOOL_NETWORK")
  fi
  docker run --rm -i \
    -v "$REPO_ROOT:/work" \
    -w "$workdir" \
    --user "$(id -u):$(id -g)" \
    -e HOME=/tmp \
    ${extra[@]+"${extra[@]}"} \
    "$image" "$@"
}

# Prints a step heading.
step() {
  printf '\n== %s\n' "$*"
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
