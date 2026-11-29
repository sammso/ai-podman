#!/bin/bash
# Build the AI development images in dependency order.
#
# Usage:
#   ./build.sh                 build everything (aibase first)
#   ./build.sh aibase|liferay|dev|android|node   build one target (aibase is NOT auto-rebuilt)
#   ./build.sh --no-cache [target]            pass --no-cache to podman build
set -euo pipefail
cd "$(dirname "$0")"

EXTRA_ARGS=()
if [[ "${1:-}" == "--no-cache" ]]; then
    EXTRA_ARGS+=(--no-cache)
    shift
fi

if [[ $# -gt 0 ]]; then
    TARGETS=("$@")
else
    TARGETS=(aibase liferay dev android node)
fi

# Newest Zed release tag (e.g. v1.30.2), resolved on the host so the liferay image's Zed layer is
# rebuilt exactly when a new release appears (a constant "latest" would stay cached forever).
# ZED_VERSION in the environment overrides (a tag, or "latest"); on lookup failure fall back to
# "latest" — that still installs the newest release, but only when the layer isn't cached.
zed_version() {
    if [[ -n "${ZED_VERSION:-}" ]]; then printf '%s' "$ZED_VERSION"; return; fi
    local tag
    tag=$(curl -fsSL --retry 2 -m 20 https://api.github.com/repos/zed-industries/zed/releases/latest 2>/dev/null \
        | sed -n 's/^  "tag_name": "\(v[^"]*\)".*/\1/p' | head -1) || true
    if [[ -n "$tag" ]]; then printf '%s' "$tag"
    else echo "WARN: could not resolve the latest Zed release; using ZED_VERSION=latest" >&2; printf 'latest'; fi
}

build_one() {
    local kit="$1"
    local -a kit_args=()
    if [[ "$kit" == liferay ]]; then
        kit_args+=(--build-arg "ZED_VERSION=$(zed_version)")
        echo "==> Zed: ${kit_args[1]#ZED_VERSION=}"
    fi
    echo "==> Building localhost/ai-${kit}:latest"
    podman build "${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}" "${kit_args[@]+"${kit_args[@]}"}" \
        -t "localhost/ai-${kit}:latest" \
        -f "${kit}/Containerfile" \
        .
}

for kit in "${TARGETS[@]}"; do
    case "$kit" in
        aibase|liferay|dev|android|node) build_one "$kit" ;;
        *) echo "Unknown target: $kit (expected aibase|liferay|dev|android|node)" >&2; exit 1 ;;
    esac
done

echo "==> Done"
podman images --filter reference='localhost/ai-*'
