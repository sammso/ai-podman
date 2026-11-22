#!/bin/bash
# Caddy binary for the Liferay reverse proxy (port 80, routed by hostname to each environment).
#
# Commands: proxy-start / proxy-stop live in liferay/scripts/ (COPYed by liferay/Containerfile);
# proxy-start generates the Caddyfile from the environment registry at start time.
# Binding :80 as the unprivileged container user needs the container's own network namespace
# + the unprivileged-port sysctl (run-sandboxed adds it for the liferay kit when NOT
# --host-network). Browse from the in-container browser/IDE, whose /etc/hosts has the .local
# aliases (added via --add-host).
set -euo pipefail

CADDY_VERSION=2.11.4
CADDY_SHA512=8220d1f013b6f27510247b2360c9e0ca9f018feebd82515f07635318b34ff9777ccc8fd0b6e6f2486ce3a33fe389fbb7db12d05baa474f4587509fb4f5ebf1c9

cd /tmp
curl -fL --retry 3 -o caddy.tar.gz \
    "https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/caddy_${CADDY_VERSION}_linux_amd64.tar.gz"
echo "${CADDY_SHA512}  caddy.tar.gz" | sha512sum -c -
tar -xzf caddy.tar.gz caddy
install -m 0755 caddy /usr/local/bin/caddy
rm -f caddy.tar.gz caddy
