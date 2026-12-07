#!/bin/bash
# Video tooling around Blender's own (bundled FFmpeg) video export: the ffmpeg/ffprobe CLI to
# check, convert (GIF, …), join image sequences and add audio, and mpv to watch the result.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends ffmpeg mpv
apt-get clean
rm -rf /var/lib/apt/lists/*

# `mpv` launcher: detached from the terminal under --gui (Wayland-native); CLI-only uses
# (--version, --help, …) pass straight through run-detached.
cat > /usr/local/bin/mpv <<'LAUNCH'
#!/bin/bash
exec run-detached /usr/bin/mpv "$@"
LAUNCH
chmod +x /usr/local/bin/mpv
ffmpeg -hide_banner -version | head -1
