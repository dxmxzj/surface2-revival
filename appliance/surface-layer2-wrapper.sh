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
    dd if=/dev/zero of=/dev/fb0 bs=7680 count=616 conv=notrunc 2>/dev/null || true
    echo 1 > /sys/class/graphics/fbcon/cursor_blink 2>/dev/null || true
    chvt 1 2>/dev/null || true
    python3 -c '
import os, fcntl, struct
banner = (
    "\033[?25h\033[2J\033[H"
    "\033[1;36m========================================================================\033[0m\r\n"
    "  \033[1;32mMicrosoft Surface 2 Smart Display Paused — Interactive Terminal (tty1)\033[0m\r\n"
    "  • Type \033[1;33mdashboard\033[0m or tap \033[1;32m[ Launch Dashboard ]\033[0m below to resume\r\n"
    "  • Type \033[1;33mdashboard kbd-off\033[0m or tap \033[1;33m[ Hide Keyboard ]\033[0m for full-screen shell\r\n"
    "  • Type \033[1;33mcast play <url>\033[0m or \033[1;33mcast remote <url>\033[0m to control Layer 2\r\n"
    "\033[1;36m========================================================================\033[0m\r\n"
)
try:
    fd = os.open("/dev/tty1", os.O_RDWR)
    fcntl.ioctl(fd, 0x5414, struct.pack("HHHH", 38, 240, 1920, 608))
    os.write(fd, banner.encode("utf-8"))
    fcntl.ioctl(fd, 0x5412, b"\n")
    os.close(fd)
except Exception:
    pass
' 2>/dev/null || true
    # Use --no-block because surface-touch-kbd.service declares Conflicts=surface-dashboard.service
    systemctl start --no-block surface-touch-kbd.service 2>/dev/null || true
fi

exit "$EXIT_CODE"
