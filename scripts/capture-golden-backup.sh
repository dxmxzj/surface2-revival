#!/bin/bash
# Capture a clean, secret-free Golden Backup of /boot/efi and / from a running Surface 2
# Includes both Layer 1 Tegra 114 BSP and Layer 2 (/opt/revival-signal-box + /etc/revival/device.env)
# while stripping per-device credentials and ephemeral runtime overrides.
# Usage: ./capture-golden-backup.sh [user@surface2-ip] [ssh-jump-host]
set -euo pipefail

TARGET="${1:-root@192.168.86.76}"
if [ $# -ge 2 ]; then
    JUMP="$2"
else
    JUMP="root@glkvm-ai-pc.tail693f4.ts.net"
fi
BACKUP_DIR="${BACKUP_DIR:-/home/dxm/surface2-backups}"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
if [ -n "$JUMP" ]; then
    SSH_OPTS+=(-J "$JUMP")
fi

echo "=== [1/2] Capturing /boot/efi partition from $TARGET ==="
ssh "${SSH_OPTS[@]}" "$TARGET" "mount /dev/mmcblk0p1 /boot/efi 2>/dev/null || true; tar -C /boot/efi -czf - ." \
    > "$BACKUP_DIR/surface2-boot-golden.tar.gz"
ls -lh "$BACKUP_DIR/surface2-boot-golden.tar.gz"

echo "=== [2/2] Capturing sanitized Ubuntu 22.04 Layer 1 + Layer 2 rootfs (/dev/mmcblk0p2) from $TARGET ==="
echo "    (Excludes Wi-Fi credentials, SSH host keys, Tailscale node state, and per-node runtime overrides)"
ssh "${SSH_OPTS[@]}" "$TARGET" "tar --one-file-system -C / \
    --exclude='./proc/*' \
    --exclude='./sys/*' \
    --exclude='./dev/*' \
    --exclude='./run/*' \
    --exclude='./tmp/*' \
    --exclude='./mnt/*' \
    --exclude='./var/cache/apt/archives/*.deb' \
    --exclude='./var/log/journal/*' \
    --exclude='./etc/wpa_supplicant/wpa_supplicant.conf' \
    --exclude='./var/lib/tailscale/tailscaled.state' \
    --exclude='./var/lib/revival-signal-box/config.json' \
    --exclude='./etc/ssh/ssh_host_*' \
    -czf - ." > "$BACKUP_DIR/surface2-rootfs-golden.tar.gz" || [ $? -eq 1 ]

ls -lh "$BACKUP_DIR/surface2-rootfs-golden.tar.gz"
echo "=== Golden Backup Complete in $BACKUP_DIR ==="
