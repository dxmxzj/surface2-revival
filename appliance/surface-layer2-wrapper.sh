#!/bin/bash
# Layer 1 -> Layer 2 Bridge Wrapper for Microsoft Surface 2 (Tegra 4 ARMv7)
# Runs the shared dxmxzj/revival-signal-box runtime natively with REVIVAL_BACKEND=tegra-drm,
# and hands off cleanly to tty1 + surface-touch-kbd.service on exit code 42.
set -uo pipefail

if [ -f /etc/revival/device.env ]; then
    set -a
    # shellcheck disable=SC1091
    source /etc/revival/device.env
    set +a
fi

# Hide fbcon blinking cursor while dashboard owns /dev/fb0
echo 0 > /sys/class/graphics/fbcon/cursor_blink 2>/dev/null || true

/opt/revival-signal-box/bin/revival-signal-box
EXIT_CODE=$?

if [ "$EXIT_CODE" -eq 42 ]; then
    echo 1 > /sys/class/graphics/fbcon/cursor_blink 2>/dev/null || true
    chvt 1 2>/dev/null || true
    printf '\033[2J\033[H\033[1;36m=== Surface 2 Smart Display Paused — Interactive tty1 ===\033[0m\r\nType "dashboard" or tap [ Launch Dashboard ] below to resume.\r\n' > /dev/tty1 2>/dev/null || true
    systemctl start surface-touch-kbd.service 2>/dev/null || true
fi

exit "$EXIT_CODE"
