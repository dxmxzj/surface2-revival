#!/bin/bash
# Comprehensive Layer 1 (Tegra 114 BSP) + Layer 2 (revival-signal-box) Health Diagnostics
# for Microsoft Surface 2.
#
# Usage:
#   On the Surface 2 itself:
#     sudo ./scripts/surface2-doctor.sh
#     (or: surface2-doctor)
#   Remotely over SSH:
#     ./scripts/surface2-doctor.sh root@192.168.86.76 [root@glkvm-ai-pc.tail693f4.ts.net]
set -euo pipefail

run_local_doctor() {
    PASS=0
    WARN=0
    FAIL=0

    ok()   { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
    warn() { echo "  [WARN] $*"; WARN=$((WARN + 1)); }
    fail() { echo "  [FAIL] $*"; FAIL=$((FAIL + 1)); }

    echo "========================================================================"
    echo "  Microsoft Surface 2 (Tegra 4) — Layer 1 + Layer 2 Appliance Doctor"
    echo "========================================================================"

    echo ""
    echo "1. SoC, Kernel & Device Tree (Layer 1 BSP)"
    KVER="$(uname -r)"
    ARCH="$(uname -m)"
    if [ -f /proc/device-tree/compatible ] && tr '\0' ' ' </proc/device-tree/compatible | grep -q "tegra114"; then
        MODEL="$(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo 'NVIDIA Tegra 114')"
        ok "Device Tree SoC verified: ${MODEL} (kernel=${KVER}, arch=${ARCH})"
    else
        warn "Non-Tegra114 or missing /proc/device-tree/compatible (kernel=${KVER}, arch=${ARCH})"
    fi

    if [ -f /boot/efi/tegra114-microsoft-surface-2.dtb ]; then
        DTB_SZ="$(stat -c '%s' /boot/efi/tegra114-microsoft-surface-2.dtb 2>/dev/null || echo '?')"
        ok "Golden DTB present at /boot/efi/tegra114-microsoft-surface-2.dtb (${DTB_SZ} bytes)"
    else
        warn "/boot/efi/tegra114-microsoft-surface-2.dtb not currently mounted (mount /dev/mmcblk0p1 /boot/efi)"
    fi

    echo ""
    echo "2. Dual-Head Display, Tegra DRM & Backlight"
    if [ -e /dev/fb0 ]; then
        VSIZE="$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null || echo 'unknown')"
        ok "Framebuffer /dev/fb0 present (virtual_size=${VSIZE})"
    else
        fail "Missing /dev/fb0 framebuffer device"
    fi

    if [ -e /dev/dri/card0 ]; then
        DSI_ST="$(cat /sys/class/drm/card0-DSI-1/status 2>/dev/null || echo 'n/a')"
        DSI_EN="$(cat /sys/class/drm/card0-DSI-1/enabled 2>/dev/null || echo 'n/a')"
        HDMI_ST="$(cat /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null || echo 'n/a')"
        HDMI_EN="$(cat /sys/class/drm/card0-HDMI-A-1/enabled 2>/dev/null || echo 'n/a')"
        ok "Tegra DRM /dev/dri/card0 ready | DSI-1: ${DSI_ST}/${DSI_EN} | HDMI-A-1: ${HDMI_ST}/${HDMI_EN}"
    else
        fail "Missing /dev/dri/card0 Tegra DRM node"
    fi

    BL_NODE="$(ls -d /sys/class/backlight/* 2>/dev/null | head -n 1 || true)"
    if [ -n "$BL_NODE" ] && [ -f "$BL_NODE/brightness" ]; then
        CUR_BL="$(cat "$BL_NODE/brightness" 2>/dev/null || echo '?')"
        MAX_BL="$(cat "$BL_NODE/max_brightness" 2>/dev/null || echo '?')"
        ok "PWM Backlight $(basename "$BL_NODE"): ${CUR_BL}/${MAX_BL}"
    else
        warn "No /sys/class/backlight/* node detected"
    fi

    echo ""
    echo "3. Input Devices (Atmel Touchscreen & Physical Keyboard) & Battery"
    TOUCH_FOUND=""
    KBD_FOUND=""
    for ev in /sys/class/input/event*; do
        [ -f "$ev/device/name" ] || continue
        ENAME="$(cat "$ev/device/name" 2>/dev/null || true)"
        case "$(echo "$ENAME" | tr '[:upper:]' '[:lower:]')" in
            *atmel*|*maxtouch*|*touch*|*03eb:843c*)
                TOUCH_FOUND="${TOUCH_FOUND}$(basename "$ev")(${ENAME}) "
                ;;
            *cover*|*keyboard*|*hid*)
                KBD_FOUND="${KBD_FOUND}$(basename "$ev")(${ENAME}) "
                ;;
        esac
    done
    if [ -n "$TOUCH_FOUND" ]; then
        ok "Touchscreen detected: ${TOUCH_FOUND}"
    else
        warn "No Atmel maXTouch touchscreen detected under /sys/class/input/event*"
    fi
    if [ -n "$KBD_FOUND" ]; then
        ok "Keyboard/HID input detected ('q'/'Esc' terminal drop active): ${KBD_FOUND}"
    else
        echo "  [INFO] No physical Type Cover / USB keyboard currently attached (touchscreen & Web UI active)"
    fi

    BAT_CAP_FILE="$(ls /sys/class/power_supply/*/capacity 2>/dev/null | head -n 1 || true)"
    if [ -n "$BAT_CAP_FILE" ]; then
        BDIR="$(dirname "$BAT_CAP_FILE")"
        BCAP="$(cat "$BAT_CAP_FILE" 2>/dev/null || echo '?')"
        BST="$(cat "$BDIR/status" 2>/dev/null || echo 'Unknown')"
        ok "Battery $(basename "$BDIR"): ${BCAP}% (${BST})"
    else
        echo "  [INFO] Power supply: AC / External Power"
    fi

    echo ""
    echo "4. Networking (Marvell mlan0 Wi-Fi & Userspace Tailscale)"
    LAN_IP="$(ip -4 -o addr show dev mlan0 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1 || true)"
    if [ -n "$LAN_IP" ]; then
        PS_STATE="$(iw dev mlan0 get power_save 2>/dev/null | awk '{print $NF}' || echo 'unknown')"
        ok "Wi-Fi mlan0 IPv4: ${LAN_IP} (power_save=${PS_STATE})"
    else
        FALLBACK_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
        if [ -n "$FALLBACK_IP" ]; then
            ok "Network IPv4: ${FALLBACK_IP}"
        else
            warn "No active IPv4 address on mlan0"
        fi
    fi

    TS_IP="$(tailscale ip -4 2>/dev/null | head -n 1 || true)"
    if [ -n "$TS_IP" ]; then
        ok "Tailscale IPv4: ${TS_IP}"
    else
        warn "Tailscale not connected (run: tailscale up --hostname=surface2 --accept-routes)"
    fi

    echo ""
    echo "5. Layer 1 & Layer 2 Runtime Services & HTTP Control Plane"
    for svc in surface-wifi.service uxplay.service; do
        if systemctl is-active --quiet "$svc" 2>/dev/null; then
            ok "${svc} is active"
        else
            warn "${svc} is not active"
        fi
    done

    if [ -d /opt/revival-signal-box/revival_box ] && [ -x /opt/revival-signal-box/bin/revival-signal-box ]; then
        ok "Layer 2 runtime installed at /opt/revival-signal-box"
    else
        warn "Layer 2 runtime not found at /opt/revival-signal-box (v1 mode or not yet installed)"
    fi

    PORT=8080
    if [ -f /etc/revival/device.env ]; then
        # shellcheck disable=SC1091
        source /etc/revival/device.env
        PORT="${REVIVAL_HTTP_PORT:-8080}"
        ok "Layer 2 config /etc/revival/device.env (backend=${REVIVAL_BACKEND:-unset}, airplay=${REVIVAL_AIRPLAY_NAME:-unset})"
    else
        warn "Missing /etc/revival/device.env"
    fi

    if [ -f /var/backups/surface2-v1/surface2_smart_receiver.py ]; then
        ok "v1 rollback backup present at /var/backups/surface2-v1/surface2_smart_receiver.py"
    fi

    if systemctl is-active --quiet surface-dashboard.service 2>/dev/null; then
        ok "surface-dashboard.service is active"
        STATUS_JSON="$(curl -fsS --max-time 4 "http://127.0.0.1:${PORT}/status" 2>/dev/null || true)"
        if [ -n "$STATUS_JSON" ]; then
            ok "HTTP API :${PORT}/status responding: ${STATUS_JSON}"
        else
            fail "surface-dashboard.service active, but http://127.0.0.1:${PORT}/status did not respond"
        fi
    elif systemctl is-active --quiet surface-touch-kbd.service 2>/dev/null; then
        ok "Interactive tty1 mode active (surface-touch-kbd.service running; run 'dashboard start' to resume Layer 2)"
    else
        fail "Neither surface-dashboard.service nor surface-touch-kbd.service is active"
    fi

    echo ""
    echo "------------------------------------------------------------------------"
    echo "  Summary: ${PASS} passed, ${WARN} warnings, ${FAIL} failed"
    echo "------------------------------------------------------------------------"
    [ "$FAIL" -eq 0 ]
}

if [ "${1:-}" = "--local" ]; then
    run_local_doctor
    exit $?
fi

if [ $# -eq 0 ] && { [ -f /proc/device-tree/compatible ] && tr '\0' ' ' </proc/device-tree/compatible 2>/dev/null | grep -q "tegra114"; }; then
    run_local_doctor
    exit $?
fi

if [ $# -eq 0 ] && [ "$(basename "$0")" = "surface2-doctor" ]; then
    run_local_doctor
    exit $?
fi

TARGET="${1:-root@192.168.86.76}"
JUMP="${2:-}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
if [ -n "$JUMP" ]; then
    SSH_OPTS+=(-J "$JUMP")
fi

ssh "${SSH_OPTS[@]}" "$TARGET" "bash -s -- --local" < "${BASH_SOURCE[0]}"
