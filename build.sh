#!/bin/bash
# Build the AI development images in dependency order.
#
# Usage:
#   ./build.sh                 build everything (aibase first)
#   ./build.sh aibase|liferay|dev|android|node|secure|blender   build one target (aibase is NOT auto-rebuilt;
#                               secure is standalone, FROM debian:trixie)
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
    TARGETS=(aibase liferay dev android node secure blender)
fi

# Newest GitHub release tag of <owner/repo>, resolved on the host and passed as a --build-arg so
# the app's layer is rebuilt exactly when a new release appears (a constant "latest" would stay
# cached forever). <VAR> in the environment overrides (a tag, or "latest"); on lookup failure fall
# back to "latest" — that still installs the newest release, but only when the layer isn't cached.
#   latest_tag <VAR> <owner/repo> <label>
latest_tag() {
    local var="$1" repo="$2" label="$3" tag
    if [[ -n "${!var:-}" ]]; then printf '%s' "${!var}"; return; fi
    tag=$(curl -fsSL --retry 2 -m 20 "https://api.github.com/repos/$repo/releases/latest" 2>/dev/null \
        | sed -n 's/^  "tag_name": "\([^"]*\)".*/\1/p' | head -1) || true
    if [[ -n "$tag" ]]; then printf '%s' "$tag"
    else echo "WARN: could not resolve the latest $label release; using $var=latest" >&2; printf 'latest'; fi
}

# Add "--build-arg VAR=<tag>" for <owner/repo> to kit_args and report it.
add_version_arg() {
    local v; v=$(latest_tag "$1" "$2" "$3")
    kit_args+=(--build-arg "$1=$v")
    echo "==> $3: $v"
}

# Newest Debian trixie(-security) version of <package> (madison), as a cache key build-arg so the
# apt layer re-runs exactly when Debian ships an update. <VAR> in the environment overrides.
#   add_debian_version_arg <VAR> <package> <label>
add_debian_version_arg() {
    local var="$1" pkg="$2" label="$3" v
    v="${!var:-}"
    if [[ -z "$v" ]]; then
        v=$(curl -fsSL --retry 2 -m 20 \
            "https://qa.debian.org/madison.php?package=$pkg&table=debian&a=amd64&s=trixie,trixie-security&text=on" \
            2>/dev/null | awk -F'|' '{gsub(/ /,"",$2); print $2}' | sort -V | tail -1) || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the Debian $label version" >&2; v=unknown; }
    fi
    kit_args+=(--build-arg "$var=$v")
    echo "==> $label: $v"
}

# Current google-chrome-stable version from Google's apt index — cache key for the secure kit's
# Widevine layer (the CDM is taken from Chrome's package). CHROME_VERSION overrides.
add_chrome_version_arg() {
    local v="${CHROME_VERSION:-}"
    if [[ -z "$v" ]]; then
        v=$(curl -fsSL --retry 2 -m 20 \
            https://dl.google.com/linux/chrome/deb/dists/stable/main/binary-amd64/Packages 2>/dev/null \
            | awk '/^Package: google-chrome-stable$/{f=1} f&&/^Version:/{print $2; exit}') || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the Chrome version (Widevine)" >&2; v=unknown; }
    fi
    kit_args+=(--build-arg "CHROME_VERSION=$v")
    echo "==> Widevine (from Chrome): $v"
}

# Newest Blender release on download.blender.org (newest BlenderX.Y/ series, newest X.Y.Z Linux
# tarball in it) — cache key so the Blender layer rebuilds on a new release. BLENDER_VERSION overrides.
add_blender_version_arg() {
    local v="${BLENDER_VERSION:-}" rel=https://download.blender.org/release series
    if [[ -z "$v" ]]; then
        series=$(curl -fsSL --retry 2 -m 20 "$rel/" 2>/dev/null \
            | grep -oE 'Blender[0-9]+\.[0-9]+/' | sort -uV | tail -1) || true
        [[ -n "$series" ]] && v=$(curl -fsSL --retry 2 -m 20 "$rel/$series" 2>/dev/null \
            | grep -oE 'blender-[0-9]+\.[0-9]+\.[0-9]+-linux-x64\.tar\.xz' \
            | sed 's/^blender-//; s/-linux.*//' | sort -uV | tail -1) || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the Blender version; using latest" >&2; v=latest; }
    fi
    kit_args+=(--build-arg "BLENDER_VERSION=$v")
    echo "==> Blender: $v"
}

# Newest release tag of Blender Lab's MCP server (projects.blender.org Gitea API).
add_blender_mcp_version_arg() {
    local v="${BLENDER_MCP_VERSION:-}"
    if [[ -z "$v" ]]; then
        v=$(curl -fsSL --retry 2 -m 20 \
            https://projects.blender.org/api/v1/repos/lab/blender_mcp/releases/latest 2>/dev/null \
            | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' 2>/dev/null) || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the Blender MCP release; using latest" >&2; v=latest; }
    fi
    kit_args+=(--build-arg "BLENDER_MCP_VERSION=$v")
    echo "==> Blender MCP: $v"
}

# Newest ROCm release on AMD's apt repo (directories named N.N.N) — the blender kit's HIP runtime
# for AMD GPU rendering. ROCM_VERSION overrides.
add_rocm_version_arg() {
    local v="${ROCM_VERSION:-}"
    if [[ -z "$v" ]]; then
        v=$(curl -fsSL --retry 2 -m 20 https://repo.radeon.com/rocm/apt/ 2>/dev/null \
            | grep -oE 'href="[0-9]+\.[0-9]+\.[0-9]+/"' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' \
            | sort -V | tail -1) || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the ROCm version; using the Containerfile default" >&2; return 0; }
    fi
    kit_args+=(--build-arg "ROCM_VERSION=$v")
    echo "==> ROCm (HIP runtime): $v"
}

# Newest SolidCraft release that isn't a nightly. All its releases are flagged prerelease, so
# GitHub's /releases/latest is a 404 for it. SOLIDCRAFT_VERSION overrides.
add_solidcraft_version_arg() {
    local v="${SOLIDCRAFT_VERSION:-}"
    if [[ -z "$v" ]]; then
        v=$(curl -fsSL --retry 2 -m 20 \
            'https://api.github.com/repos/tangency-labs/solidcraft/releases?per_page=20' 2>/dev/null \
            | python3 -c 'import json,sys
print(next(r["tag_name"] for r in json.load(sys.stdin) if "-nightly" not in r["tag_name"] and not r.get("draft")))' \
            2>/dev/null) || true
        [[ -n "$v" ]] || { echo "WARN: could not resolve the SolidCraft release; using latest" >&2; v=latest; }
    fi
    kit_args+=(--build-arg "SOLIDCRAFT_VERSION=$v")
    echo "==> SolidCraft: $v"
}

build_one() {
    local kit="$1"
    local -a kit_args=()
    case "$kit" in
        liferay) add_version_arg ZED_VERSION zed-industries/zed Zed ;;
        secure)
            add_debian_version_arg CHROMIUM_VERSION chromium "Chromium (Debian)"
            add_chrome_version_arg
            add_version_arg PHOTOCRAFT_VERSION storytold/photocraft PhotoCraft
            add_version_arg FILMCRAFT_VERSION storytold/filmcraft FilmCraft
            add_version_arg PDFCRAFT_VERSION storytold/pdfcraft PdfCraft
            add_version_arg WORDCRAFT_VERSION storytold/wordcraft WordCraft ;;
        blender)
            add_rocm_version_arg
            add_blender_version_arg
            add_blender_mcp_version_arg
            add_solidcraft_version_arg ;;
    esac
    echo "==> Building localhost/ai-${kit}:latest"
    podman build "${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}" "${kit_args[@]+"${kit_args[@]}"}" \
        -t "localhost/ai-${kit}:latest" \
        -f "${kit}/Containerfile" \
        .
}

for kit in "${TARGETS[@]}"; do
    case "$kit" in
        aibase|liferay|dev|android|node|secure|blender) build_one "$kit" ;;
        *) echo "Unknown target: $kit (expected aibase|liferay|dev|android|node|secure|blender)" >&2; exit 1 ;;
    esac
done

echo "==> Done"
podman images --filter reference='localhost/ai-*'
