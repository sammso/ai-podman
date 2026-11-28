#!/bin/bash
# fnm (Node version manager) system-wide, plus preinstalled Node versions and an `nvm` alias.
#
# Usage: install-node-versions.sh [version…]   (default: 20 22; NODE_DEFAULT picks the default, 22)
#
# fnm must NOT live under $HOME: a --persist-work HOME of /work would shadow it and ephemeral
# runs would lose it. So the binary goes in /usr/local/bin and the version store in /opt/fnm
# (FNM_DIR, set in the Containerfile), world-writable so uid 1000 can `fnm install <v>` at
# runtime. The AI CLIs keep using base's system Node; fnm just prepends the selected version.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

FNM_VERSION=v1.39.0
FNM_ZIP_SHA256=7807664f39d39fc518da1c35ba0181e4b3267603c4b1dedeb4b5fc6ae440a224

apt-get update
apt-get install -y --no-install-recommends unzip
apt-get clean
rm -rf /var/lib/apt/lists/*

cd /tmp
curl -fL --retry 3 -o fnm-linux.zip \
    "https://github.com/Schniz/fnm/releases/download/${FNM_VERSION}/fnm-linux.zip"
echo "${FNM_ZIP_SHA256}  fnm-linux.zip" | sha256sum -c -
unzip -o fnm-linux.zip fnm -d /usr/local/bin
chmod +x /usr/local/bin/fnm
rm -f fnm-linux.zip

# Preinstall the requested Node lines; default 22 (matches base). Versions are baked and shared
# across all runs. World-writable so the container user can add more with `fnm install`.
NODE_VERSIONS=("$@")
((${#NODE_VERSIONS[@]})) || NODE_VERSIONS=(20 22)
NODE_DEFAULT="${NODE_DEFAULT:-22}"
export FNM_DIR=/opt/fnm
install -d "$FNM_DIR"
for v in "${NODE_VERSIONS[@]}"; do fnm install "$v"; done
fnm default "$NODE_DEFAULT"
chmod -R a+rwX "$FNM_DIR"

# Activate fnm in every interactive shell: the default version, plus auto-switch on `cd` into a
# dir with .node-version / .nvmrc. profile.d covers login shells; appending to /etc/bash.bashrc
# covers interactive non-login shells (which do not read profile.d).
cat > /etc/profile.d/fnm.sh <<'EOF'
export FNM_DIR=/opt/fnm
if command -v fnm >/dev/null 2>&1; then
    eval "$(fnm env --use-on-cd --shell bash)"
fi
EOF

# `nvm` compatibility: a shell function (so `nvm use` changes THIS shell) mapping the common nvm
# subcommands onto fnm. Real nvm is not used: it refuses to run while NPM_CONFIG_PREFIX is set,
# and aibase sets that to /opt/npm for the AI CLIs.
cat >> /etc/profile.d/fnm.sh <<'EOF'
nvm() {
    local cmd="${1:-help}"; (($#)) && shift
    _nvm_lts_installed() {   # newest installed even-major (LTS) version, e.g. v22.11.0
        fnm list 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' \
            | awk -F'[v.]' '$2 % 2 == 0' | sort -V | tail -1
    }
    case "$cmd" in
        install)
            if [[ "${1:-}" == "lts/*" || "${1:-}" == "--lts" ]]; then
                fnm install --lts && fnm use "$(_nvm_lts_installed)"
            else
                fnm install "$@" && fnm use "$@"
            fi ;;
        use)
            if [[ "${1:-}" == "lts/*" || "${1:-}" == "--lts" ]]; then
                fnm use "$(_nvm_lts_installed)"
            else
                fnm use "$@"
            fi ;;
        ls|list)        fnm list "$@" ;;
        ls-remote)      fnm list-remote "$@" ;;
        current)        fnm current ;;
        version)        fnm exec --using="${1:?usage: nvm version <v>}" node -v ;;
        uninstall)      fnm uninstall "$@" ;;
        alias)
            if [[ "${1:-}" == default && -n "${2:-}" ]]; then fnm default "$2"
            elif (($# == 2)); then fnm alias "$2" "$1"
            else fnm list | grep -E 'default|lts' || true; fi ;;
        unalias)        fnm unalias "$@" ;;
        exec)           local v="${1:?usage: nvm exec <version> <cmd…>}"; shift; fnm exec --using="$v" "$@" ;;
        run)            local v="${1:?usage: nvm run <version> [args…]}"; shift; fnm exec --using="$v" node "$@" ;;
        which)          fnm exec --using="${1:-default}" which node ;;
        help|--help|-h|*)
            echo "nvm here is fnm underneath (fnm $(fnm --version 2>/dev/null | cut -d' ' -f2)). Supported:"
            echo "  nvm install [v|lts/*]   nvm use [v|lts/*]   nvm ls   nvm ls-remote   nvm current"
            echo "  nvm alias default <v>   nvm uninstall <v>   nvm exec <v> <cmd>   nvm run <v> <args>   nvm which [v]"
            echo "  (no version: read from .nvmrc / .node-version; for anything else use fnm directly)"
            case "$cmd" in help|--help|-h) return 0 ;; *) echo "nvm: unsupported command '$cmd'" >&2; return 1 ;; esac ;;
    esac
}
EOF
cat /etc/profile.d/fnm.sh >> /etc/bash.bashrc
