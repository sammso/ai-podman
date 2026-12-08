#!/bin/bash
# SolidCraft (github.com/tangency-labs/solidcraft, Apache-2.0/MIT): parametric 3D CAD in pure Rust
# (wgpu). The .deb ships the GUI `solidcraft` and `solidcraft-cli`, whose `mcp` subcommand is the
# MCP server for AI agents (stdio):
#   AI CLI ⇐ MCP/stdio ⇒ solidcraft-cli mcp ⇐ control channel 127.0.0.1:27878 ⇒ SolidCraft window
# (no window running → the MCP server models headless).
#   install-solidcraft.sh <tag|latest>   — build.sh resolves the newest non-nightly tag.
# Every SolidCraft release is flagged "prerelease" (so GitHub's /releases/latest is a 404) and
# nightlies are published alongside: "latest" = the newest release whose tag has no -nightly.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
TAG="${1:-${SOLIDCRAFT_VERSION:-latest}}"
API=https://api.github.com/repos/tangency-labs/solidcraft/releases

work=$(mktemp -d)
if [[ "$TAG" == latest ]]; then
    curl -fsSL --retry 3 -H 'Accept: application/vnd.github+json' -o "$work/rel.json" "$API?per_page=20"
else
    curl -fsSL --retry 3 -H 'Accept: application/vnd.github+json' -o "$work/rel.json" "$API/tags/$TAG"
fi
# -> "<tag> <url> <sha256>" for solidcraft-<ver>-linux-x86_64.deb
read -r TAG URL SHA256 < <(python3 -I - "$work/rel.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
if isinstance(data, list):
    data = next((r for r in data if "-nightly" not in r["tag_name"] and not r.get("draft")), None)
    if data is None:
        sys.exit("no non-nightly SolidCraft release found")
want = f"solidcraft-{data['tag_name'].lstrip('v')}-linux-x86_64.deb"
for a in data.get("assets", []):
    if a["name"] == want:
        d = a.get("digest") or ""
        if not d.startswith("sha256:"):
            sys.exit(f"no sha256 digest published for {want}")
        print(data["tag_name"], a["browser_download_url"], d.split(":", 1)[1])
        break
else:
    sys.exit(f"{want} not found in release {data.get('tag_name')}")
PY
)
echo "Installing SolidCraft $TAG"
curl -fL --retry 3 -o "$work/solidcraft.deb" "$URL"
echo "$SHA256  $work/solidcraft.deb" | sha256sum -c -

# Its Recommends (Mesa Vulkan/EGL for wgpu, the file-dialog portal) explicitly, plus the LXQt portal
# backend: rfd's open/save dialogs go through xdg-desktop-portal on the session bus, which
# sandboxes don't get from the host — the launcher gives each launch a private bus where the portal
# is D-Bus-activated (same approach as the secure kit's ArtCraft apps).
apt-get update
apt-get install -y --no-install-recommends "$work/solidcraft.deb" \
    mesa-vulkan-drivers libegl-mesa0 dbus xdg-desktop-portal xdg-desktop-portal-lxqt
apt-get clean
rm -rf /var/lib/apt/lists/* "$work"
install -d /etc/xdg/xdg-desktop-portal
printf '[preferred]\ndefault=lxqt\n' > /etc/xdg/xdg-desktop-portal/portals.conf

# GUI launcher: detach from the terminal, private session bus, control channel ON (loopback of the
# container's own network namespace, per-launch token in the user's config) so `solidcraft-cli mcp`
# bridges agents to the open window.
cat > /usr/local/bin/solidcraft <<'LAUNCH'
#!/bin/bash
# SolidCraft (needs --gui). Agents reach the open window through `solidcraft-cli mcp`.
case "${1:-}" in -h|--help|-V|--version) exec /usr/bin/solidcraft "$@" ;; esac
dbus=(); [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] || dbus=(dbus-run-session --)
exec run-detached "${dbus[@]}" /usr/bin/solidcraft --control "${SOLIDCRAFT_CONTROL_PORT:-27878}" "$@"
LAUNCH
chmod +x /usr/local/bin/solidcraft

# Build check: binaries resolve all libraries and the CLI runs.
for b in /usr/bin/solidcraft /usr/bin/solidcraft-cli; do
    if ldd "$b" | grep 'not found'; then echo "missing libraries for $b" >&2; exit 1; fi
done
solidcraft-cli --version
