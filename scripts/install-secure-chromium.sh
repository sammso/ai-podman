#!/bin/bash
# Chromium for the secure kit: Debian's `chromium` package (installed by install-secure-base.sh)
# plus a managed DNS policy and the `chromium` launcher (/usr/local/bin shadows /usr/bin).
set -euo pipefail

# Managed policy: DNS-over-HTTPS pinned to Cloudflare (the container's resolv.conf is
# 1.1.1.1/1.0.0.1 too — see lib-sandbox.sh), so browser lookups never use another resolver.
install -d /etc/chromium/policies/managed
cat > /etc/chromium/policies/managed/secure-dns.json <<'JSON'
{
  "DnsOverHttpsMode": "secure",
  "DnsOverHttpsTemplates": "https://cloudflare-dns.com/dns-query"
}
JSON

cat > /usr/local/bin/chromium <<'LAUNCH'
#!/bin/bash
# Chromium (Debian), Wayland-native — needs --gui and an unlocked encrypted home.
secure-require-home || exit 1
args=(--ozone-platform=wayland --user-data-dir="$HOME/.config/chromium")
appid="$(ai-env-color --appid 2>/dev/null)"; [[ -n "$appid" ]] && args+=(--class="$appid")
color="$(ai-env-color 2>/dev/null)";         [[ -n "$color" ]] && args+=(--set-user-color="$color")
exec run-detached /usr/bin/chromium "${args[@]}" "$@"
LAUNCH
chmod +x /usr/local/bin/chromium
