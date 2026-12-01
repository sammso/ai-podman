#!/bin/bash
# ArtCraft "Crafting Apps" (getartcraft.com, Apache-2.0/MIT, pure Rust + wgpu — no GTK/Electron)
# for the secure kit: PhotoCraft (images), FilmCraft (video), PdfCraft (PDF), WordCraft (.docx).
#
# Usage: install-craft-apps.sh <app>=<tag|latest> ...   e.g. photocraft=v0.23.1 wordcraft=latest
# build.sh resolves each app's newest GitHub release tag on the host and passes it in, so this
# layer rebuilds exactly when one of them ships. Each .deb is checked against the sha256 digest
# GitHub publishes for the asset, then installed with apt (which pulls its few runtime libs).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

debs=()
for spec in "$@"; do
    app="${spec%%=*}"; tag="${spec#*=}"; [[ -n "$tag" && "$tag" != "$spec" ]] || tag=latest
    api="https://api.github.com/repos/storytold/$app/releases"
    if [[ "$tag" == latest ]]; then rel="$api/latest"; else rel="$api/tags/$tag"; fi
    curl -fsSL --retry 3 -H 'Accept: application/vnd.github+json' -o /tmp/rel.json "$rel"
    # -> "<tag> <url> <sha256>" for <app>-<ver>-linux-x86_64.deb
    read -r TAG URL SHA256 < <(python3 -I - "$app" /tmp/rel.json <<'PY'
import json, sys
app, path = sys.argv[1], sys.argv[2]
rel = json.load(open(path))
want = f"{app}-{rel['tag_name'].lstrip('v')}-linux-x86_64.deb"
for a in rel.get("assets", []):
    if a["name"] == want:
        d = a.get("digest") or ""
        if not d.startswith("sha256:"):
            sys.exit(f"no sha256 digest published for {want}")
        print(rel["tag_name"], a["browser_download_url"], d.split(":", 1)[1])
        break
else:
    sys.exit(f"{want} not found in {app} release {rel.get('tag_name')}")
PY
)
    echo "Installing $app $TAG (requested: $tag)"
    curl -fL --retry 3 -o "/tmp/$app.deb" "$URL"
    echo "$SHA256  /tmp/$app.deb" | sha256sum -c -
    debs+=("/tmp/$app.deb")

    # GUI launcher: refuse while the encrypted home is locked, detach from the terminal.
    cat > "/usr/local/bin/$app" <<LAUNCH
#!/bin/bash
# $app (ArtCraft) — needs --gui and an unlocked encrypted home.
secure-require-home || exit 1
# File open/save dialogs (rfd) go through xdg-desktop-portal on the session bus, which sandboxes
# don't get from the host: give each launch a private bus, where the portal (LXQt file chooser)
# is D-Bus-activated on first use.
dbus=(); [[ -n "\${DBUS_SESSION_BUS_ADDRESS:-}" ]] || dbus=(dbus-run-session --)
exec run-detached "\${dbus[@]}" /usr/bin/$app "\$@"
LAUNCH
    chmod +x "/usr/local/bin/$app"
done
rm -f /tmp/rel.json

apt-get update
apt-get install -y --no-install-recommends "${debs[@]}"
apt-get clean
rm -rf /var/lib/apt/lists/* "${debs[@]}"
