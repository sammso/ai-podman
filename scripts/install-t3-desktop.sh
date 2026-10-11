#!/bin/bash
# T3 Code desktop app (Electron) — the GUI for the T3 control plane (t3.codes). Surfaced on the
# host like Claude Desktop / ChatGPT. Pinned + sha512-verified. Bump by refetching the release's
# latest-linux.yml for the new version + the .deb sha512 (its base64 value decoded to hex):
#   https://github.com/pingdotgg/t3code/releases
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

T3_VERSION=0.0.45
T3_SHA512=008aee786d654fc93e5bf661f6ca5fc3147ea0aebf772fd10e85d356b148492e2a80efd32d560a121f91fdc358cce8603258050fbf572e7c2e007e065dd56f74
T3_URL="https://github.com/pingdotgg/t3code/releases/download/v${T3_VERSION}/T3-Code-${T3_VERSION}-amd64.deb"

cd /tmp
curl -fL --retry 3 --retry-all-errors -o t3code.deb "$T3_URL"
echo "${T3_SHA512}  t3code.deb" | sha512sum -c -
apt-get update
apt-get install -y --no-install-recommends ./t3code.deb   # resolves the GTK/Electron deps
apt-get clean
rm -f t3code.deb
rm -rf /var/lib/apt/lists/*
