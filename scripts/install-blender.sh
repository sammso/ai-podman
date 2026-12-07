#!/bin/bash
# Blender — official Linux build from download.blender.org (sha256-checked), in /opt/blender,
# plus a `blender` launcher that runs the GUI detached (Wayland-native) under --gui.
#   BLENDER_VERSION=X.Y.Z (resolved by build.sh; "latest" = newest on download.blender.org)
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
V="${1:-${BLENDER_VERSION:-latest}}"
REL=https://download.blender.org/release

if [[ "$V" == latest ]]; then
    series=$(curl -fsSL "$REL/" | grep -oE 'Blender[0-9]+\.[0-9]+/' | sort -uV | tail -1)
    V=$(curl -fsSL "$REL/$series" | grep -oE 'blender-[0-9]+\.[0-9]+\.[0-9]+-linux-x64\.tar\.xz' \
        | sed 's/^blender-//; s/-linux.*//' | sort -uV | tail -1)
fi
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad Blender version: $V" >&2; exit 1; }
series="Blender${V%.*}"
tarball="blender-$V-linux-x64.tar.xz"

# Runtime libraries the official build expects from the system (it bundles the rest).
apt-get update
apt-get install -y --no-install-recommends \
    xz-utils libxi6 libxxf86vm1 libxfixes3 libxrender1 libxkbcommon0 libxkbcommon-x11-0 libsm6 \
    libice6 libx11-xcb1 libgl1 libegl1 libglx-mesa0 libgl1-mesa-dri mesa-vulkan-drivers \
    libvulkan1 libwayland-client0 libwayland-cursor0 libwayland-egl1 libdecor-0-0 \
    libdecor-0-plugin-1-gtk libdbus-1-3 libfontconfig1 libfreetype6 libsdl2-2.0-0
apt-get clean
rm -rf /var/lib/apt/lists/*

work=$(mktemp -d)
curl -fsSL --retry 3 -o "$work/$tarball" "$REL/$series/$tarball"
curl -fsSL --retry 3 -o "$work/sums" "$REL/$series/blender-$V.sha256"
want=$(awk -v f="$tarball" '$2==f{print $1}' "$work/sums")
[[ -n "$want" ]] || { echo "no sha256 for $tarball" >&2; exit 1; }
echo "$want  $work/$tarball" | sha256sum -c -
rm -rf /opt/blender && install -d /opt/blender
tar -xJf "$work/$tarball" -C /opt/blender --strip-components=1
rm -rf "$work"

# Missing shared libraries would only show at GUI start — fail the build instead.
if ldd /opt/blender/blender | grep 'not found'; then echo "Blender: missing libraries" >&2; exit 1; fi
/opt/blender/blender -b --factory-startup --version | head -1

# `blender` launcher: GUI → detached from the terminal (logs in $XDG_RUNTIME_DIR/gui-blender.log),
# Wayland-native when a Wayland session is present (Blender picks it from $WAYLAND_DISPLAY).
# Background/CLI use (-b, --command, --version, -h, …) runs in the foreground as usual.
cat > /usr/local/bin/blender <<'LAUNCH'
#!/bin/bash
for a in "$@"; do
    case "$a" in
        -b|--background|--command|-c|--version|-v|--help|-h)
            exec /opt/blender/blender "$@" ;;
    esac
done
# --online-mode: the MCP add-on only starts its (localhost) bridge when online access is allowed.
exec run-detached /opt/blender/blender --online-mode "$@"
LAUNCH
chmod +x /usr/local/bin/blender
echo "Blender $V installed in /opt/blender"
