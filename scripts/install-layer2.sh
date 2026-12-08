#!/bin/bash
# Upgrade / Deploy Shared Layer 2 (dxmxzj/revival-signal-box) onto Surface 2 (Tegra 4 ARMv7)
# Uses zero-container native systemd mode (`tegra-drm` backend) so the custom 5.17.0-rc3
# Tegra kernel does not require container cgroup/overlayfs recompilation.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root: sudo ./scripts/install-layer2.sh [--name Surface2]"
    exit 1
fi

AIRPLAY_NAME="Surface2"
LAYER2_REPO="https://github.com/dxmxzj/revival-signal-box.git"

while [ $# -gt 0 ]; do
    case "$1" in
        --name) AIRPLAY_NAME="$2"; shift 2 ;;
        --layer2-repo) LAYER2_REPO="$2"; shift 2 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

echo "[Surface2-BSP] Deploying shared Layer 2 (revival-signal-box, tegra-drm backend)..."
TMP_SRC="/tmp/revival-signal-box-src"
rm -rf "$TMP_SRC"
if [ -d "/opt/revival-signal-box-src" ]; then
    cp -r /opt/revival-signal-box-src "$TMP_SRC"
else
    git clone --depth 1 "$LAYER2_REPO" "$TMP_SRC"
fi

"$TMP_SRC/install-native.sh"
rm -rf "$TMP_SRC"

mkdir -p /etc/revival
if [ ! -f /etc/revival/device.env ]; then
    cp "$REPO_ROOT/config/device.env.example" /etc/revival/device.env
fi
sed -i "s/^REVIVAL_AIRPLAY_NAME=.*/REVIVAL_AIRPLAY_NAME=\"${AIRPLAY_NAME}\"/" /etc/revival/device.env

cp "$REPO_ROOT/appliance/surface-layer2-wrapper.sh" /usr/local/bin/surface-layer2-wrapper.sh
chmod +x /usr/local/bin/surface-layer2-wrapper.sh
cp "$REPO_ROOT/systemd/surface-dashboard.service" /etc/systemd/system/surface-dashboard.service

systemctl daemon-reload
systemctl restart surface-dashboard.service
echo "[Surface2-BSP] Layer 2 active! Status: curl http://127.0.0.1:8080/status"
