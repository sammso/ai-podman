#!/bin/bash
# AMD HIP runtime (ROCm) for GPU rendering on AMD cards — runtime only, no compilers: Blender's
# official build ships precompiled Cycles HIP kernels (incl. RDNA 3.5 / Strix Halo gfx1151) and
# HIP-RT, and dlopens libamdhip64.so.6/.7 at start; without it Cycles shows no HIP device.
#   install-rocm-hip.sh <rocm-version>   (e.g. 7.2.4; build.sh resolves the newest)
# From AMD's apt repo (repo.radeon.com, signed); hip-runtime-amd pulls comgr, hsa-rocr, rocm-core
# (~550 MB). Ubuntu's own libdrm-amdgpu1 satisfies its libdrm dependency, so the separate amdgpu
# (kernel driver) repo isn't needed — the host's amdgpu driver is used via /dev/kfd + /dev/dri.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
VER="${1:?usage: install-rocm-hip.sh <rocm-version>}"
. /etc/os-release   # VERSION_CODENAME (noble)

apt-get update
apt-get install -y --no-install-recommends ca-certificates curl gnupg
install -d -m 0755 /etc/apt/keyrings
curl -fsSL --retry 3 https://repo.radeon.com/rocm/rocm.gpg.key | gpg --dearmor > /etc/apt/keyrings/rocm.gpg
gpg --show-keys --with-fingerprint /etc/apt/keyrings/rocm.gpg | sed -n '1,3p'
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] https://repo.radeon.com/rocm/apt/$VER $VERSION_CODENAME main" \
    > /etc/apt/sources.list.d/rocm.list
# Prefer AMD's builds of the ROCm packages (same names may exist in Ubuntu universe, older).
cat > /etc/apt/preferences.d/rocm-pin-600 <<'PIN'
Package: *
Pin: origin repo.radeon.com
Pin-Priority: 600
PIN

apt-get update
apt-get install -y --no-install-recommends hip-runtime-amd rocminfo
apt-get clean
rm -rf /var/lib/apt/lists/*

# Blender dlopens libamdhip64.so.N by soname: put ROCm's lib dir on the loader path.
echo /opt/rocm/lib > /etc/ld.so.conf.d/rocm.conf
ldconfig
# rocminfo (is the GPU visible?) on PATH — ROCm installs it in /opt/rocm/bin.
ln -sf /opt/rocm/bin/rocminfo /usr/local/bin/rocminfo

# Build check: the runtime resolves completely.
lib=$(ldconfig -p | awk '/libamdhip64\.so\.[0-9]+ /{print $NF; exit}')
[[ -n "$lib" ]] || { echo "libamdhip64 not on the loader path" >&2; exit 1; }
if ldd "$lib" | grep 'not found'; then echo "missing libraries for $lib" >&2; exit 1; fi
echo "HIP runtime: $lib (ROCm $(cat /opt/rocm/.info/version 2>/dev/null || echo "$VER"))"
