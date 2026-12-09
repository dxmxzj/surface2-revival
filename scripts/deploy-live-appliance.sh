#!/bin/bash
# Deploy or update BOTH Layer 1 (Tegra 114 BSP appliance scripts, systemd units, Golden DTB)
# AND Layer 2 (dxmxzj/revival-signal-box native runtime + /etc/revival/device.env) over SSH
# to a live Microsoft Surface 2, while backing up v1 surface2_smart_receiver.py and installing
# surface2-rollback-v1 + surface2-doctor.
#
# Usage:
#   ./scripts/deploy-live-appliance.sh [root@surface2-ip] [ssh-jump-host] [--name Surface2-1]
#   (Pass "" as the 2nd argument to connect directly over LAN/Tailscale without a jump host)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AIRPLAY_NAME=""
POSITIONAL=()

while [ $# -gt 0 ]; do
    case "$1" in
        --name)
            AIRPLAY_NAME="$2"
            shift 2
            ;;
        --no-jump)
            JUMP_OVERRIDE=""
            HAS_JUMP_OVERRIDE=1
            shift
            ;;
        *)
            POSITIONAL+=("$1")
            shift
            ;;
    esac
done

TARGET="${POSITIONAL[0]:-root@192.168.86.76}"
if [ "${HAS_JUMP_OVERRIDE:-0}" -eq 1 ]; then
    JUMP="$JUMP_OVERRIDE"
elif [ "${#POSITIONAL[@]}" -ge 2 ]; then
    JUMP="${POSITIONAL[1]}"
else
    JUMP="root@glkvm-ai-pc.tail693f4.ts.net"
fi

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
if [ -n "$JUMP" ]; then
    SSH_OPTS+=(-J "$JUMP")
fi

# Locate or stage dxmxzj/revival-signal-box locally on workstation so target Surface 2
# does not require direct outbound GitHub access during SSH deployment.
CLEANUP_DIR=""
cleanup() {
    if [ -n "$CLEANUP_DIR" ] && [ -d "$CLEANUP_DIR" ]; then
        rm -rf "$CLEANUP_DIR"
    fi
}
trap cleanup EXIT

LAYER2_REPO_URL="${LAYER2_REPO_URL:-https://github.com/dxmxzj/revival-signal-box.git}"
if [ -n "${LAYER2_SRC_DIR:-}" ] && [ -f "${LAYER2_SRC_DIR}/install-native.sh" ]; then
    STAGE_L2="$LAYER2_SRC_DIR"
elif [ -f "$(dirname "$REPO_DIR")/revival-signal-box/install-native.sh" ]; then
    STAGE_L2="$(dirname "$REPO_DIR")/revival-signal-box"
else
    CLEANUP_DIR="$(mktemp -d)"
    echo "=== Staging Layer 2 (dxmxzj/revival-signal-box) into ${CLEANUP_DIR} ==="
    git clone --depth 1 "$LAYER2_REPO_URL" "$CLEANUP_DIR/revival-signal-box"
    STAGE_L2="$CLEANUP_DIR/revival-signal-box"
fi

BUNDLE_DIR="$(mktemp -d)"
if [ -z "$CLEANUP_DIR" ]; then
    CLEANUP_DIR="$BUNDLE_DIR"
else
    BUNDLE_SUB="$BUNDLE_DIR"
    trap 'rm -rf "$CLEANUP_DIR" "$BUNDLE_SUB"' EXIT
fi

mkdir -p "$BUNDLE_DIR/layer1" "$BUNDLE_DIR/layer2"
cp -r "$REPO_DIR/appliance" "$REPO_DIR/systemd" "$REPO_DIR/config" "$REPO_DIR/boot" "$REPO_DIR/scripts" "$BUNDLE_DIR/layer1/"
cp -r "$STAGE_L2/revival_box" "$STAGE_L2/bin" "$STAGE_L2/mcp" "$STAGE_L2/install-native.sh" "$BUNDLE_DIR/layer2/"

echo "=== Streaming Layer 1 (Tegra 114 BSP) + Layer 2 (revival-signal-box) to ${TARGET} ==="
tar -C "$BUNDLE_DIR" -czf - . | ssh "${SSH_OPTS[@]}" "$TARGET" "
set -euo pipefail
STAGE=/tmp/surface2-v2-deploy
rm -rf \"\$STAGE\"
mkdir -p \"\$STAGE\"
tar -C \"\$STAGE\" -xzf -

echo '[1/5] Backing up grandfathered v1 receiver & service unit to /var/backups/surface2-v1...'
mkdir -p /var/backups/surface2-v1
if [ -f /usr/local/bin/surface2_smart_receiver.py ] && [ ! -f /var/backups/surface2-v1/surface2_smart_receiver.py ]; then
    cp -a /usr/local/bin/surface2_smart_receiver.py /var/backups/surface2-v1/surface2_smart_receiver.py
elif [ -f \"\$STAGE/layer1/appliance/surface2_smart_receiver.py\" ] && [ ! -f /var/backups/surface2-v1/surface2_smart_receiver.py ]; then
    install -m 0755 \"\$STAGE/layer1/appliance/surface2_smart_receiver.py\" /var/backups/surface2-v1/surface2_smart_receiver.py
fi
if [ -f /etc/systemd/system/surface-dashboard.service ] && grep -q 'surface2_smart_receiver.py' /etc/systemd/system/surface-dashboard.service; then
    cp -a /etc/systemd/system/surface-dashboard.service /var/backups/surface2-v1/surface-dashboard.service.v1
fi

echo '[2/5] Installing Layer 1 Tegra 114 BSP scripts, Golden DTB & systemd units...'
for f in \"\$STAGE/layer1/appliance/\"*; do
    bname=\"\$(basename \"\$f\")\"
    rm -f \"/usr/local/bin/\$bname\"
    install -m 0755 \"\$f\" \"/usr/local/bin/\$bname\"
done

mkdir -p /etc/systemd/system/getty@tty1.service.d /lib/systemd/system-shutdown
cp -f \
    \"\$STAGE/layer1/systemd/surface-wifi.service\" \
    \"\$STAGE/layer1/systemd/surface-dashboard.service\" \
    \"\$STAGE/layer1/systemd/surface-touch-kbd.service\" \
    \"\$STAGE/layer1/systemd/surface-touch-init.service\" \
    \"\$STAGE/layer1/systemd/surface-panel-reset.service\" \
    \"\$STAGE/layer1/systemd/uxplay.service\" \
    /etc/systemd/system/
cp -f \"\$STAGE/layer1/systemd/autologin.conf\" /etc/systemd/system/getty@tty1.service.d/autologin.conf
install -m 0755 \"\$STAGE/layer1/systemd/surface-fet4-off\" /lib/systemd/system-shutdown/surface-fet4-off

mount /dev/mmcblk0p1 /boot/efi 2>/dev/null || true
if [ -d /boot/efi ]; then
    cp -f \"\$STAGE/layer1/boot/tegra114-microsoft-surface-2.dtb\" /boot/efi/tegra114-microsoft-surface-2.dtb
fi

sed -i 's/^#RuntimeWatchdogSec=.*/RuntimeWatchdogSec=30s/' /etc/systemd/system.conf
sed -i 's/^#RebootWatchdogSec=.*/RebootWatchdogSec=5s/' /etc/systemd/system.conf
sed -i 's/^#DefaultTimeoutStopSec=.*/DefaultTimeoutStopSec=5s/' /etc/systemd/system.conf

echo '[3/5] Installing Layer 2 native runtime (/opt/revival-signal-box) & /etc/revival/device.env...'
chmod +x \"\$STAGE/layer2/install-native.sh\"
\"\$STAGE/layer2/install-native.sh\"

# Re-install Surface 2 Layer-2-aware cast/dashboard wrappers & rollback/doctor tools
rm -f /usr/local/bin/cast /usr/local/bin/dashboard
install -m 0755 \"\$STAGE/layer1/appliance/cast\" /usr/local/bin/cast
install -m 0755 \"\$STAGE/layer1/appliance/dashboard\" /usr/local/bin/dashboard
ln -sf /usr/local/bin/dashboard /usr/local/bin/start-dashboard
ln -sf /usr/local/bin/dashboard /usr/local/bin/stop-dashboard
install -m 0755 \"\$STAGE/layer1/scripts/rollback-to-v1.sh\" /usr/local/bin/surface2-rollback-v1
install -m 0755 \"\$STAGE/layer1/scripts/surface2-doctor.sh\" /usr/local/bin/surface2-doctor

mkdir -p /etc/revival
if [ ! -f /etc/revival/device.env ]; then
    cp \"\$STAGE/layer1/config/device.env.example\" /etc/revival/device.env
fi
if [ -n '${AIRPLAY_NAME}' ]; then
    sed -i 's/^REVIVAL_AIRPLAY_NAME=.*/REVIVAL_AIRPLAY_NAME=\"${AIRPLAY_NAME}\"/' /etc/revival/device.env
    sed -i -E 's|(ExecStart=/usr/bin/uxplay -n )[^ ]+|\1${AIRPLAY_NAME}|' /etc/systemd/system/uxplay.service
fi

echo '[4/5] Reloading systemd and restarting Layer 1 + Layer 2 appliance services...'
systemctl stop surface-touch-kbd.service 2>/dev/null || true
systemctl daemon-reload
systemctl enable surface-panel-reset.service surface-touch-init.service surface-wifi.service surface-dashboard.service uxplay.service
systemctl restart surface-dashboard.service
if [ -n '${AIRPLAY_NAME}' ]; then
    systemctl restart uxplay.service || true
fi

for _ in 1 2 3 4 5 6; do
    curl -fsS http://127.0.0.1:8080/status >/dev/null 2>&1 && break
    sleep 0.5
done

rm -rf \"\$STAGE\"
sync

echo '[5/5] Running surface2-doctor verification...'
/usr/local/bin/surface2-doctor --local
"
echo "=== Layer 1 + Layer 2 Deployment Complete on ${TARGET} ==="
