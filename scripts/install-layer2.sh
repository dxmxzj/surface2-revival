#!/bin/bash
# Upgrade / Deploy Shared Layer 2 (dxmxzj/revival-signal-box) onto Surface 2 (Tegra 4 ARMv7)
# Uses zero-container native systemd mode (`tegra-drm` backend) so the custom 5.17.0-rc3
# Tegra kernel does not require container cgroup/overlayfs recompilation, while backing up
# grandfathered v1 surface2_smart_receiver.py for instant 1-command rollback.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root: sudo ./scripts/install-layer2.sh [--name Surface2] [--layer2-repo <url-or-path>]"
    exit 1
fi

AIRPLAY_NAME=""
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

echo "[Surface2-BSP] Backing up v1 monolithic receiver to /var/backups/surface2-v1/..."
mkdir -p /var/backups/surface2-v1
if [ -f /usr/local/bin/surface2_smart_receiver.py ] && [ ! -f /var/backups/surface2-v1/surface2_smart_receiver.py ]; then
    cp -a /usr/local/bin/surface2_smart_receiver.py /var/backups/surface2-v1/surface2_smart_receiver.py
elif [ -f "$REPO_ROOT/appliance/surface2_smart_receiver.py" ] && [ ! -f /var/backups/surface2-v1/surface2_smart_receiver.py ]; then
    install -m 0755 "$REPO_ROOT/appliance/surface2_smart_receiver.py" /var/backups/surface2-v1/surface2_smart_receiver.py
fi

if [ -f /etc/systemd/system/surface-dashboard.service ] && grep -q "surface2_smart_receiver.py" /etc/systemd/system/surface-dashboard.service; then
    cp -a /etc/systemd/system/surface-dashboard.service /var/backups/surface2-v1/surface-dashboard.service.v1
fi

echo "[Surface2-BSP] Deploying shared Layer 2 (revival-signal-box, tegra-drm backend)..."
TMP_SRC="/tmp/revival-signal-box-src"
rm -rf "$TMP_SRC"
if [ -d "$LAYER2_REPO" ] && [ -f "$LAYER2_REPO/install-native.sh" ]; then
    cp -r "$LAYER2_REPO" "$TMP_SRC"
elif [ -d "/opt/revival-signal-box-src" ] && [ -f "/opt/revival-signal-box-src/install-native.sh" ]; then
    cp -r /opt/revival-signal-box-src "$TMP_SRC"
else
    git clone --depth 1 "$LAYER2_REPO" "$TMP_SRC"
fi

chmod +x "$TMP_SRC/install-native.sh"
"$TMP_SRC/install-native.sh"
rm -rf "$TMP_SRC"

mkdir -p /etc/revival
if [ ! -f /etc/revival/device.env ]; then
    cp "$REPO_ROOT/config/device.env.example" /etc/revival/device.env
fi
if [ -n "$AIRPLAY_NAME" ]; then
    sed -i "s/^REVIVAL_AIRPLAY_NAME=.*/REVIVAL_AIRPLAY_NAME=\"${AIRPLAY_NAME}\"/" /etc/revival/device.env
    if [ -f /etc/systemd/system/uxplay.service ]; then
        sed -i -E "s|(ExecStart=/usr/bin/uxplay -n )[^ ]+|\1${AIRPLAY_NAME}|" /etc/systemd/system/uxplay.service
    fi
fi

# Install Layer 1 -> Layer 2 wrapper, enhanced CLI wrappers, rollback & doctor tools
install -m 0755 "$REPO_ROOT/appliance/surface-layer2-wrapper.sh" /usr/local/bin/surface-layer2-wrapper.sh
rm -f /usr/local/bin/cast /usr/local/bin/dashboard
install -m 0755 "$REPO_ROOT/appliance/cast" /usr/local/bin/cast
install -m 0755 "$REPO_ROOT/appliance/dashboard" /usr/local/bin/dashboard
ln -sf /usr/local/bin/dashboard /usr/local/bin/start-dashboard
ln -sf /usr/local/bin/dashboard /usr/local/bin/stop-dashboard
install -m 0755 "$REPO_ROOT/scripts/rollback-to-v1.sh" /usr/local/bin/surface2-rollback-v1
install -m 0755 "$REPO_ROOT/scripts/surface2-doctor.sh" /usr/local/bin/surface2-doctor

cp "$REPO_ROOT/systemd/surface-dashboard.service" /etc/systemd/system/surface-dashboard.service

systemctl stop surface-touch-kbd.service 2>/dev/null || true
systemctl daemon-reload
systemctl enable surface-dashboard.service
systemctl restart surface-dashboard.service
if [ -n "$AIRPLAY_NAME" ] && systemctl is-enabled --quiet uxplay.service 2>/dev/null; then
    systemctl restart uxplay.service || true
fi

for _ in 1 2 3 4 5 6; do
    curl -fsS http://127.0.0.1:8080/status >/dev/null 2>&1 && break
    sleep 0.5
done

echo "[Surface2-BSP] Layer 2 active! Running surface2-doctor verification..."
/usr/local/bin/surface2-doctor --local
