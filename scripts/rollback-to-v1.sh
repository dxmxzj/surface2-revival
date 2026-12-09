#!/bin/bash
# Roll back a Surface 2 from Layer 2 (revival-signal-box) to the grandfathered v1 monolithic
# receiver (surface2_smart_receiver.py).
#
# Usage:
#   On the Surface 2 itself:
#     sudo ./scripts/rollback-to-v1.sh
#     (or: sudo surface2-rollback-v1)
#   Remotely over SSH from your workstation:
#     ./scripts/rollback-to-v1.sh root@192.168.86.76 [root@glkvm-ai-pc.tail693f4.ts.net]
set -euo pipefail

run_local_rollback() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "ERROR: Please run rollback as root (sudo $0)"
        exit 1
    fi

    echo "=== Rolling back Surface 2 to v1 Monolithic Receiver (surface2_smart_receiver.py) ==="
    BACKUP_DIR="/var/backups/surface2-v1"
    RECEIVER_BIN="/usr/local/bin/surface2_smart_receiver.py"

    if [ -f "${BACKUP_DIR}/surface2_smart_receiver.py" ]; then
        install -m 0755 "${BACKUP_DIR}/surface2_smart_receiver.py" "$RECEIVER_BIN"
        echo "[+] Restored ${RECEIVER_BIN} from ${BACKUP_DIR}/surface2_smart_receiver.py"
    elif [ -f "$RECEIVER_BIN" ]; then
        chmod +x "$RECEIVER_BIN"
        echo "[+] Using existing ${RECEIVER_BIN}"
    else
        SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        CANDIDATE="$(dirname "$SCRIPT_DIR")/appliance/surface2_smart_receiver.py"
        if [ -f "$CANDIDATE" ]; then
            install -m 0755 "$CANDIDATE" "$RECEIVER_BIN"
            echo "[+] Installed ${RECEIVER_BIN} from repo ${CANDIDATE}"
        else
            echo "ERROR: Could not locate surface2_smart_receiver.py backup in ${BACKUP_DIR} or ${RECEIVER_BIN}"
            exit 1
        fi
    fi

    if [ -f "${BACKUP_DIR}/surface-dashboard.service.v1" ]; then
        cp -f "${BACKUP_DIR}/surface-dashboard.service.v1" /etc/systemd/system/surface-dashboard.service
    else
        cat << 'EOF' > /etc/systemd/system/surface-dashboard.service
[Unit]
Description=Surface 2 Dual-Display Smart Dashboard & Hardware YU12 Stream Receiver (v1 Monolithic)
After=network.target surface-wifi.service getty@tty1.service
Conflicts=surface-touch-kbd.service

[Service]
Type=simple
User=root
ExecStart=/usr/bin/python3 /usr/local/bin/surface2_smart_receiver.py
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    fi

    systemctl stop surface-touch-kbd.service 2>/dev/null || true
    systemctl daemon-reload
    systemctl enable surface-dashboard.service
    systemctl restart surface-dashboard.service

    for _ in 1 2 3 4 5 6; do
        if curl -fsS http://127.0.0.1:8080/status >/dev/null 2>&1; then
            break
        fi
        sleep 0.5
    done

    echo "[+] Active :8080/status:"
    curl -s http://127.0.0.1:8080/status || true
    echo ""
    echo "=== Rollback to v1 Complete ==="
    echo "To upgrade back to Layer 2 anytime, run: sudo ./scripts/install-layer2.sh (or ./scripts/deploy-live-appliance.sh)"
}

if [ "${1:-}" = "--local" ]; then
    run_local_rollback
    exit 0
fi

# Auto-detect if invoked directly on the Surface 2 with no SSH target arguments
if [ $# -eq 0 ] && { [ -f /proc/device-tree/compatible ] && tr '\0' ' ' </proc/device-tree/compatible 2>/dev/null | grep -q "tegra114"; }; then
    run_local_rollback
    exit 0
fi

if [ $# -eq 0 ] && [ "$(basename "$0")" = "surface2-rollback-v1" ]; then
    run_local_rollback
    exit 0
fi

TARGET="${1:-root@192.168.86.76}"
JUMP="${2:-}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
if [ -n "$JUMP" ]; then
    SSH_OPTS+=(-J "$JUMP")
fi

echo "=== Executing Remote Rollback to v1 on ${TARGET} ==="
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$REPO_DIR/appliance/surface2_smart_receiver.py" ]; then
    ssh "${SSH_OPTS[@]}" "$TARGET" "mkdir -p /var/backups/surface2-v1"
    scp "${SSH_OPTS[@]}" "$REPO_DIR/appliance/surface2_smart_receiver.py" "$TARGET:/var/backups/surface2-v1/surface2_smart_receiver.py"
fi
ssh "${SSH_OPTS[@]}" "$TARGET" "bash -s -- --local" < "${BASH_SOURCE[0]}"
