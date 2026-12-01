#!/bin/bash
# File manager + image viewer + archive manager for the secure kit, and the file associations between all its apps.
# PCManFM-Qt / LXImage-Qt (Qt6, Wayland-native): Qt rather than GTK4, whose Debian trixie build
# crashes on KDE Plasma 6.8 — and libfm-qt makes thumbnails in-process, so no D-Bus/tumbler is
# needed (sandboxes have no host session bus). Thumbnails cache in ~/.cache (encrypted home).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends \
    pcmanfm-qt lximage-qt qt6-wayland ffmpegthumbnailer \
    lxqt-archiver 7zip zip unzip bzip2 \
    xdg-desktop-portal xdg-desktop-portal-lxqt
apt-get clean
rm -rf /var/lib/apt/lists/*

# Desktop entries that go through the guarded /usr/local/bin launchers (refuse while the home is
# locked). The Craft apps' own entries already Exec their bare names, which resolve there.
install -d /usr/local/share/applications
sed 's|^Exec=/usr/bin/chromium|Exec=chromium|' /usr/share/applications/chromium.desktop \
    > /usr/local/share/applications/chromium.desktop

# Default apps (double-click in the file manager, xdg-open).
img="image/png image/jpeg image/gif image/webp image/bmp image/tiff image/svg+xml image/avif image/heic image/x-icon"
vid="video/mp4 video/x-m4v video/quicktime video/x-matroska video/webm video/vnd.avi video/x-msvideo video/mpeg video/3gpp"
arc="application/x-7z-compressed application/zip application/x-tar application/x-compressed-tar application/x-xz-compressed-tar application/x-bzip2-compressed-tar application/x-zstd-compressed-tar application/zstd application/gzip application/x-xz application/x-bzip2"
doc="application/vnd.openxmlformats-officedocument.wordprocessingml.document application/vnd.oasis.opendocument.text application/msword application/rtf"
{
    echo "[Default Applications]"
    for m in $img; do echo "$m=lximage-qt.desktop"; done
    for m in image/vnd.adobe.photoshop image/x-psd image/openraster; do echo "$m=ai.storyteller.photocraft.desktop"; done
    for m in $vid; do echo "$m=ai.storyteller.filmcraft.desktop"; done
    echo "application/pdf=ai.storyteller.pdfcraft.desktop"
    for m in $doc; do echo "$m=ai.storyteller.wordcraft.desktop"; done
    for m in text/html application/xhtml+xml x-scheme-handler/http x-scheme-handler/https; do
        echo "$m=chromium.desktop"
    done
    for m in $arc; do echo "$m=lxqt-archiver.desktop"; done
    echo "inode/directory=pcmanfm-qt.desktop"
} > /etc/xdg/mimeapps.list
update-desktop-database /usr/local/share/applications /usr/share/applications 2>/dev/null || true

# PCManFM-Qt's Compress… / Extract here menu items: use LXQt Archiver (encrypted 7z/zip via 7zip).
# Only the `lxqt` profile sets this; the `files` launcher runs the default profile.
install -d /etc/xdg/pcmanfm-qt/default
printf '[System]\nArchiver=lxqt-archiver\n' > /etc/xdg/pcmanfm-qt/default/settings.conf

# File chooser for apps that use xdg-desktop-portal (the ArtCraft apps' open/save dialogs via
# rfd): the LXQt backend (Qt/libfm-qt dialog, same as PCManFM-Qt), regardless of the host's
# desktop. The portal is D-Bus-activated on each app's private session bus (see the launchers).
install -d /etc/xdg/xdg-desktop-portal
printf '[preferred]\ndefault=lxqt\n' > /etc/xdg/xdg-desktop-portal/portals.conf
