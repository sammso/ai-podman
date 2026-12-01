#!/bin/bash
# Minimal runtime for the secure kit (Debian trixie, no AI tooling): Chromium from Debian,
# gocryptfs/FUSE for the encrypted home, GPU (Vulkan/EGL for the wgpu-based Craft apps) and
# fonts. Creates the `ubuntu` user (uid 1000) the sandbox scripts expect.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends \
    ca-certificates curl xz-utils python3 less procps locales bash-completion fzf \
    gocryptfs fuse3 util-linux \
    chromium chromium-l10n \
    fonts-dejavu fonts-noto-core fonts-noto-color-emoji fonts-liberation \
    libgl1 libegl1 libgles2 mesa-vulkan-drivers libgl1-mesa-dri libva2 libva-drm2 \
    libvulkan1 libwayland-client0 libxkbcommon0 \
    xdg-utils desktop-file-utils hicolor-icon-theme adwaita-icon-theme
sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen
apt-get clean
rm -rf /var/lib/apt/lists/*

# Same container user as the ubuntu-based kits (lib-sandbox.sh sets USER=ubuntu, --user 1000).
id ubuntu >/dev/null 2>&1 || useradd -m -u 1000 -U -s /bin/bash ubuntu

# The encrypted home is FUSE-mounted over $HOME, which must start empty (gocryptfs refuses a
# non-empty mountpoint). Skeleton files are copied in on first unlock instead (secure-unlock).
find /home/ubuntu -mindepth 1 -delete
chown ubuntu:ubuntu /home/ubuntu && chmod 700 /home/ubuntu
