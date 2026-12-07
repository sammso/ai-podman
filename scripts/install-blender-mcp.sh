#!/bin/bash
# Blender Lab's official MCP server (projects.blender.org/lab/blender_mcp, GPL-3.0):
#   AI client ⇐ MCP/stdio ⇒ blender-mcp ⇐ TCP localhost:9876 ⇒ Blender add-on "mcp"
# - blender-mcp: Python package in a venv (/opt/blender-mcp), at the pinned release tag.
# - add-on: the release's extension zip, installed in Blender's SYSTEM extensions repo (so it
#   works whatever $HOME is) and enabled by a startup script; it auto-starts its TCP bridge when
#   the GUI opens (needs online access → the `blender` launcher passes --online-mode).
#   BLENDER_MCP_VERSION=<tag> (resolved by build.sh) or "latest".
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
TAG="${1:-${BLENDER_MCP_VERSION:-latest}}"
API=https://projects.blender.org/api/v1/repos/lab/blender_mcp
REPO=https://projects.blender.org/lab/blender_mcp.git

apt-get update
apt-get install -y --no-install-recommends python3-venv git
apt-get clean
rm -rf /var/lib/apt/lists/*

work=$(mktemp -d)
if [[ "$TAG" == latest ]]; then
    curl -fsSL "$API/releases/latest" -o "$work/rel.json"
else
    curl -fsSL "$API/releases/tags/$TAG" -o "$work/rel.json"
fi
read -r TAG ZIP_URL < <(python3 -I - "$work/rel.json" <<'PY'
import json, re, sys
r = json.load(open(sys.argv[1]))
z = [a["browser_download_url"] for a in r["assets"] if re.fullmatch(r"mcp-[0-9.]+\.zip", a["name"])]
if not z:
    sys.exit("no mcp-<ver>.zip asset in release " + r["tag_name"])
print(r["tag_name"], z[0])
PY
)
echo "Blender MCP $TAG"

# MCP server.
python3 -m venv /opt/blender-mcp
/opt/blender-mcp/bin/pip install --no-cache-dir --quiet "git+$REPO@$TAG#subdirectory=mcp"
ln -sf /opt/blender-mcp/bin/blender-mcp /usr/local/bin/blender-mcp

# Add-on → Blender's built-in "system" extensions repo (<ver>/extensions/system; Blender lists
# that repo only once the directory exists, so unpack the extension zip there directly).
curl -fsSL --retry 3 -o "$work/mcp.zip" "$ZIP_URL"
ver_dir=$(find /opt/blender -maxdepth 1 -type d -regex '.*/[0-9]+\.[0-9]+' | head -1)
install -d "$ver_dir/extensions/system/mcp"
python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' \
    "$work/mcp.zip" "$ver_dir/extensions/system/mcp"
[[ -f "$ver_dir/extensions/system/mcp/blender_manifest.toml" ]] \
    || { echo "MCP add-on: unexpected zip layout" >&2; ls -R "$ver_dir/extensions/system" >&2; exit 1; }
chmod -R a+rX "$ver_dir/extensions"
rm -rf "$work"

# Enable it for every user/HOME. System startup scripts run BEFORE the extension system is up
# (bl_ext doesn't exist yet), so just list the add-on in the preferences; Blender's own add-on
# loading (addon_utils.reset_all, right after the startup scripts) then imports and registers it.
cat > "$ver_dir/scripts/startup/ai_dev_mcp_enable.py" <<'PY'
# ai-dev: enable Blender Lab's MCP add-on (system extensions repo) in every profile, so its
# bridge auto-starts on localhost:9876 when the GUI opens (blender launcher: --online-mode).
import bpy

_MOD = "bl_ext.system.mcp"


def register():
    addons = bpy.context.preferences.addons
    if _MOD not in addons:
        addons.new().module = _MOD


def unregister():
    pass
PY

# Check (fresh HOME): the startup script enabled the add-on from the system repo.
HOME=$(mktemp -d) /opt/blender/blender -b --online-mode --python-exit-code 1 --python-expr \
    "import bpy; assert 'bl_ext.system.mcp' in bpy.context.preferences.addons, 'MCP add-on not enabled'; print('MCP add-on enabled')"
blender-mcp --help >/dev/null
