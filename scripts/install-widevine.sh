#!/bin/bash
# Widevine CDM for the secure kit's Chromium, so DRM video (Netflix, Spotify, …) plays.
# Debian's chromium is built with Widevine support but can't ship the proprietary CDM, and
# non-Chrome builds don't get it from the component updater. We take it from Google Chrome's
# apt-signed package (downloaded + verified by apt, NOT installed) and bundle it next to the
# Chromium binary, where Chromium loads it: /usr/lib/chromium/WidevineCdm/. The Google repo,
# key and package are removed again afterwards. Widevine L3 (software) — services cap quality.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends gpg

KEYRING=/etc/apt/keyrings/google-chrome.gpg
LIST=/etc/apt/sources.list.d/google-chrome.list
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://dl.google.com/linux/linux_signing_key.pub | gpg --dearmor -o "$KEYRING"
echo "deb [arch=amd64 signed-by=$KEYRING] https://dl.google.com/linux/chrome/deb/ stable main" > "$LIST"
apt-get update -o Dir::Etc::sourcelist="$LIST" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0

work=$(mktemp -d)
( cd "$work" && apt-get download google-chrome-stable )
dpkg-deb -x "$work"/google-chrome-stable_*.deb "$work/x"

src="$work/x/opt/google/chrome/WidevineCdm"
[[ -f "$src/_platform_specific/linux_x64/libwidevinecdm.so" ]] \
    || { echo "WidevineCdm not found in the Chrome package" >&2; exit 1; }
rm -rf /usr/lib/chromium/WidevineCdm
cp -r "$src" /usr/lib/chromium/WidevineCdm
chmod -R a+rX /usr/lib/chromium/WidevineCdm
python3 -I -c 'import json; m=json.load(open("/usr/lib/chromium/WidevineCdm/manifest.json")); print("Widevine CDM", m.get("version"))'

# Leave no Google repo, key or package behind.
rm -rf "$work" "$LIST" "$KEYRING"
apt-get purge -y --auto-remove gpg
apt-get clean
rm -rf /var/lib/apt/lists/*
