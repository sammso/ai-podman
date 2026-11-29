#!/bin/bash
# Zed editor (zed.dev) for the liferay kit — GPU (Vulkan/wgpu), Wayland-native: run under --gui.
#
# Version: ZED_VERSION (build arg) — "latest" (default) resolves the newest stable GitHub release
# at build time; a tag like v1.30.2 pins it. build.sh resolves the newest tag on the host and
# passes it as --build-arg, so this layer is rebuilt exactly when Zed ships a new release.
# Integrity: the tarball is checked against the sha256 digest GitHub publishes for the asset.
#
# TypeScript support is built into Zed. Java comes from Zed's `java` extension (jdtls); extensions
# and language servers live under $HOME, so the `zed` launcher seeds ~/.config/zed/settings.json
# on first run to auto-install it (see /etc/ai-dev/zed/settings.json).
set -euo pipefail

ZED_VERSION="${ZED_VERSION:-latest}"
ASSET=zed-linux-x86_64.tar.gz
API=https://api.github.com/repos/zed-industries/zed/releases

if [[ "$ZED_VERSION" == latest ]]; then REL_URL="$API/latest"; else REL_URL="$API/tags/$ZED_VERSION"; fi
curl -fsSL --retry 3 -H 'Accept: application/vnd.github+json' -o /tmp/zed-release.json "$REL_URL"

# -> "<tag> <download-url> <sha256>"
read -r TAG URL SHA256 < <(python3 -I - "$ASSET" /tmp/zed-release.json <<'PY'
import json, sys
asset, path = sys.argv[1], sys.argv[2]
rel = json.load(open(path))
for a in rel.get("assets", []):
    if a["name"] == asset:
        digest = a.get("digest") or ""
        if not digest.startswith("sha256:"):
            sys.exit(f"no sha256 digest published for {asset} in {rel['tag_name']}")
        print(rel["tag_name"], a["browser_download_url"], digest.split(":", 1)[1])
        break
else:
    sys.exit(f"{asset} not found in release {rel.get('tag_name')}")
PY
)
rm -f /tmp/zed-release.json
echo "Installing Zed ${TAG} (requested: ${ZED_VERSION})"

cd /tmp
curl -fL --retry 3 -o zed.tar.gz "$URL"
echo "${SHA256}  zed.tar.gz" | sha256sum -c -
rm -rf /opt/zed.app
tar -xzf zed.tar.gz -C /opt          # -> /opt/zed.app/{bin/zed,libexec/zed-editor,lib,share}
rm -f zed.tar.gz
chmod -R a+rX /opt/zed.app
printf '%s\n' "$TAG" > /opt/zed.app/VERSION

# Default settings, copied to ~/.config/zed/settings.json on first launch (never overwritten).
#  - auto_update off: /opt is read-only for the user; rebuild the image to update.
#  - trust_all_worktrees: skip Zed's restricted mode (which keeps language servers off until a
#    folder is trusted) — the sandbox container is the trust boundary here.
#  - java extension auto-installs (jdtls); current jdtls needs JDK 25+, so pin it to 25-sys rather than
#    SDKMAN's `current` (which follows `sdk default`, 21 by default).
install -d /etc/ai-dev/zed
cat > /etc/ai-dev/zed/settings.json <<'EOF'
// Seeded by the ai-liferay image on first `zed` launch — edit freely, it is never overwritten.
// Template: /etc/ai-dev/zed/settings.json
{
  "auto_update": false,
  "session": {
    "trust_all_worktrees": true
  },
  "auto_install_extensions": {
    "java": true
  },
  "lsp": {
    "jdtls": {
      "settings": {
        "java_home": "/opt/sdkman/candidates/java/25-sys"
      }
    }
  },
  "languages": {
    "Java": { "tab_size": 4 },
    "TypeScript": { "tab_size": 2 },
    "TSX": { "tab_size": 2 },
    "JavaScript": { "tab_size": 2 }
  }
}
EOF

# Launcher: seed settings once, then hand off to Zed's CLI (which detaches the editor itself, so
# `zed --wait <file>` and friends keep working).
cat > /usr/local/bin/zed <<'EOF'
#!/bin/bash
# Zed editor — needs the container started with --gui (Wayland + GPU; no --x11 required).
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json"
if [[ ! -e "$cfg" && -f /etc/ai-dev/zed/settings.json ]]; then
    mkdir -p "$(dirname "$cfg")" && cp /etc/ai-dev/zed/settings.json "$cfg"
fi
exec /opt/zed.app/bin/zed "$@"
EOF
chmod +x /usr/local/bin/zed
