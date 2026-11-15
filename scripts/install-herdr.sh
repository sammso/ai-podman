#!/bin/bash
# herdr (herdr.dev) — background runtime that keeps coding agents (Claude Code, Codex, …)
# running persistently. Single static binary; installed system-wide (the official installer
# targets ~/.local/bin, which a --persist-work HOME of /work shadows).
#
# Also installs the Herdr desktop app (herdr-app, a GUI for terminals + coding agents) and the
# herdr-core (`hc`) it runs its terminals on. Both are pinned + sha256-verified tarballs from
# releases.herdr.dev; the app's self-updater can't replace the root-owned copy, so rebuild to
# bump. Bump by reading the manifests (version + linux-x86_64 url/sha256):
#   https://releases.herdr.dev/app/latest.json   https://releases.herdr.dev/core/latest.json
set -euo pipefail

HERDR_VERSION=v0.8.2
HERDR_SHA256=976150a14d490c94b243ea2e1a7eb2dfb67f12e36b182db90936f6728e6aecf4
HERDR_URL="https://github.com/herdrdev/herdr/releases/download/${HERDR_VERSION}/herdr-linux-x86_64"

# The app needs herdr-core >= the app manifest's core_min (0.1.11 for app 0.1.15).
HERDR_CORE_VERSION=0.1.21
HERDR_CORE_SHA256=78424755c10a40dde38a0bdb55c20ac19706e9ae05ed68fc2acf1fcff0d941c1
HERDR_CORE_URL="https://releases.herdr.dev/core/${HERDR_CORE_VERSION}/herdr-core-linux-x86_64.tar.gz"

HERDR_APP_VERSION=0.1.15
HERDR_APP_SHA256=f99e1e04be82c0e10b2f69ee7403ca34386f480d92511df5865af4703e7655dd
HERDR_APP_URL="https://releases.herdr.dev/app/${HERDR_APP_VERSION}/herdr-app-linux-x86_64.tar.gz"

cd /tmp
curl -fL --retry 3 -o herdr "$HERDR_URL"
echo "${HERDR_SHA256}  herdr" | sha256sum -c -
install -m 0755 herdr /usr/local/bin/herdr
rm -f herdr

# --- herdr-core (`hc`): runs the app's terminals ---
mkdir -p /tmp/herdr-core
curl -fL --retry 3 -o herdr-core.tar.gz "$HERDR_CORE_URL"
echo "${HERDR_CORE_SHA256}  herdr-core.tar.gz" | sha256sum -c -
tar -xzf herdr-core.tar.gz -C /tmp/herdr-core
install -m 0755 /tmp/herdr-core/herdr-core /usr/local/bin/herdr-core
ln -sf herdr-core /usr/local/bin/hc
rm -rf herdr-core.tar.gz /tmp/herdr-core

# --- herdr-app: the desktop GUI (wgpu/Vulkan, Wayland-native; libs come with Chrome/mesa) ---
curl -fL --retry 3 -o herdr-app.tar.gz "$HERDR_APP_URL"
echo "${HERDR_APP_SHA256}  herdr-app.tar.gz" | sha256sum -c -
rm -rf /opt/herdr-app
tar -xzf herdr-app.tar.gz -C /opt        # -> /opt/herdr-app/{herdr-app,herdr-app.svg,...}
chmod -R a+rX /opt/herdr-app
rm -f herdr-app.tar.gz

# No args opens the window, detached from the terminal; subcommands (ls, status, commands,
# --skill, ...) stay attached so their output/exit are usable.
cat > /usr/local/bin/herdr-app <<'EOF'
#!/bin/bash
case "${1:-}" in
    "") exec run-detached /opt/herdr-app/herdr-app ;;
    *)  exec /opt/herdr-app/herdr-app "$@" ;;
esac
EOF
chmod +x /usr/local/bin/herdr-app
