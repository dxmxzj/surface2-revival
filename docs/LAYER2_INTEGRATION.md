# Layer 2 (`revival-signal-box`) Integration on Surface 2 (`v2-layered`)

> [!NOTE]
> The **`main`** branch is grandfathered untouched as the original standalone `surface2_smart_receiver.py` v1 appliance.
> This **`v2-layered`** branch preserves **100% of Surface 2's Tegra 114 Layer 1 BSP** (custom `5.17.0-rc3` ARMhf kernel, Golden DTB, TPS65090 `FET4` panel reset, `SOR` HDMI PHY high-drive calibration, Marvell `mlan0` Wi-Fi watchdog, two-tier fast USB-to-eMMC installer, and `tty1` Framebuffer On-Screen Touch Keyboard) while upgrading the display control plane to **[`dxmxzj/revival-signal-box`](https://github.com/dxmxzj/revival-signal-box)** (`tegra-drm` backend).

---

## 1. Two-Layer Architecture (`surface2-revival` + `revival-signal-box`)

Unlike `x86_64` Debian mainline kernels on the **HP Stream 7** and **Intel Compute Stick** (which run Layer 2 inside a Podman container with `REVIVAL_BACKEND=wayland-vaapi`), the Surface 2 boots a static `5.17.0-rc3` 32-bit `armhf` kernel (`boot.efi`) lacking container namespace/`CONFIG_TUN` options and drives dual displays via Tegra 4 hardware `YU12` DRM overlay planes + `/dev/fb0`.

On Surface 2, `revival-signal-box` runs in **zero-container native systemd mode** (`/opt/revival-signal-box` via `install-native.sh` + `/usr/local/bin/surface-layer2-wrapper.sh`) with `REVIVAL_BACKEND=tegra-drm`:

| Layer | Repository | Responsibilities on Microsoft Surface 2 (Tegra 4 T114) |
| :--- | :--- | :--- |
| **Layer 1 (BSP)** | `dxmxzj/surface2-revival` (`v2-layered`) | UEFI boot chain, `tegra114-microsoft-surface-2.dtb`, TPS65090 `FET4` panel power-cycle, `mwifiex_sdio` Wi-Fi (`surface-wifi.service`), userspace Tailscale, `uxplay.service`, `surface-touch-kbd.py` (`tty1` QWERTY touch keyboard), `/etc/revival/device.env`, and `surface-layer2-wrapper.sh` (`exit 42` -> `tty1` handoff). |
| **Layer 2 (Control Plane + `tegra-drm`)** | `dxmxzj/revival-signal-box` (`main`) | Responsive 1080p clock & telemetry dashboard, **Remote-Rendered Dashboard** fetcher, `:8080` Web UI & REST API, Unified Fleet MCP server (`mcp_revival.py`), `DrmMasterManager` + 2s Micro-HDMI hotplug daemon, mid-stream dual-head `YU12` DRM overlay playback (`Plane 42 -> CRTC 64` HDMI + `Plane 76 -> CRTC 98` DSI), PWM backlight control, Atmel touchscreen hit-boxes, and physical Type Cover / USB keyboard `'q'` / `'Esc'` drop-to-terminal listener. |

### Preserved Tegra 114 Hardware Guarantees in `revival_box/backends/tegra_drm.py`
- **Persistent DRM Master (`DrmMasterManager`):** Holds `DRM_IOCTL_SET_MASTER` on `/dev/dri/card0` during idle and streaming so kernel `drm_fb_helper_hotplug_event()` never modesets or blanks `CRTC 98` (internal 1080p Samsung `DSI-1` panel) when Micro-HDMI is plugged or unplugged.
- **2-Second `sync_hdmi_hotplug` Background Thread (Zero DDC I2C Spam):** Checks sysfs `card0-HDMI-A-1/{status,enabled}` before issuing `DRM_IOCTL_MODE_GETCONNECTOR`, preventing 2-second I2C timeouts on `7000c700.i2c`. Dynamically resolves `DSI` (`CRTC 98`) vs `HDMI` (`CRTC 64`) to prevent CRTC collisions, clones the active `fb_id` at `1920x1080@60` (with forced CEA-861 `1920x1080@60` `148.5 MHz` struct fallback when Micro-HDMI adapters fail EDID DDC), and **keeps `DISA` (`CRTC 64`) active on HDMI unplug** so shared Tegra 114 display power domains never blank `DSI-1`.
- **Mid-Stream Micro-HDMI Hotplug:** Monitors `card0-HDMI-A-1/enabled` and `hotplug_generation` inside `_run_overlay_stream` so plugging in a Micro-HDMI cable or GLKVM mid-video dynamically binds `Plane 42 -> CRTC 64` alongside `Plane 76 -> CRTC 98` with zero interruption.
- **Tegra 114 `SOR` HDMI PHY Calibration & `PLL_X` 1.608 GHz Video Boost:** Verifies `/proc/device-tree/compatible` (`nvidia,tegra114`) and Tegra CAR clock/reset registers (`0x60006000`) before programming `hdmi@54280000` high-drive TMDS registers or boosting Cortex-A15 `PLL_X` (`divn=134`) during video decode.
- **Physical Keyboard `'q'` / `'Esc'` + Touchscreen Drop-to-Terminal:** Pressing **`q`** (`KEY_Q=16`) or **`Esc`** (`KEY_ESC=1`) on an attached Surface Type Cover / USB / GLKVM keyboard (or tapping `[ Terminal (tty1) ]` on the Atmel touchscreen) triggers `exit 42`, causing `surface-layer2-wrapper.sh` to restore `tty1` (38 rows) and launch `surface-touch-kbd.service`.

---

## 2. Live SSH Deployment & On-Device Upgrade

### Option A: Push Layer 1 + Layer 2 Remotely over SSH (`deploy-live-appliance.sh`)
From your workstation, deploy both Layer 1 (`appliance/`, `systemd/`, Golden DTB) and Layer 2 (`dxmxzj/revival-signal-box` native runtime + `/etc/revival/device.env`) in a single atomic transaction (works even if the Surface 2 has no direct outbound GitHub internet access):

```bash
# Via jump host (default jump: root@glkvm-ai-pc.tail693f4.ts.net):
./scripts/deploy-live-appliance.sh root@192.168.86.76 root@glkvm-ai-pc.tail693f4.ts.net --name "Surface2-1"

# Direct LAN or Tailscale SSH (no jump host):
./scripts/deploy-live-appliance.sh root@100.x.x.4 "" --name "Surface2-1"
```

### Option B: Upgrade Directly on the Surface 2 (`install-layer2.sh`)
```bash
git clone -b v2-layered https://github.com/dxmxzj/surface2-revival.git
cd surface2-revival
sudo ./scripts/install-layer2.sh --name "Surface2-1"
```

Both scripts automatically:
1. Back up the grandfathered v1 `/usr/local/bin/surface2_smart_receiver.py` and v1 `surface-dashboard.service` into `/var/backups/surface2-v1/`.
2. Install `/opt/revival-signal-box`, `/etc/revival/device.env`, `/usr/local/bin/cast`, `/usr/local/bin/dashboard`, `/usr/local/bin/surface2-rollback-v1`, and `/usr/local/bin/surface2-doctor`.
3. Restart `surface-dashboard.service` and run `surface2-doctor` health verification.

---

## 3. Health Diagnostics (`surface2-doctor.sh`) & Instant v1 Rollback (`rollback-to-v1.sh`)

### Run Appliance Health Diagnostics
```bash
# On the Surface 2:
sudo surface2-doctor

# Or remotely over SSH from your workstation:
./scripts/surface2-doctor.sh root@192.168.86.76 root@glkvm-ai-pc.tail693f4.ts.net
```
Verifies Tegra 114 DTB, `/dev/fb0` (`1920,1080`), `/dev/dri/card0` (`DSI-1` & `HDMI-A-1`), PWM backlight, Atmel maXTouch touchscreen & Type Cover/USB keyboard nodes, battery telemetry, Marvell `mlan0` Wi-Fi (`power_save off`), Tailscale, systemd units, and live `:8080/status` JSON output.

### 1-Command Rollback to Grandfathered v1 (`surface2_smart_receiver.py`)
If you ever want to revert a tablet back to the standalone v1 monolithic receiver without reflashing:

```bash
# On the Surface 2:
sudo surface2-rollback-v1
# (or: sudo ./scripts/rollback-to-v1.sh)

# Or remotely over SSH from your workstation:
./scripts/rollback-to-v1.sh root@192.168.86.76 root@glkvm-ai-pc.tail693f4.ts.net
```

---

## 4. Layer 2 CLI Reference (`cast` & `dashboard`)

```bash
# Stream Casting (auto-starts surface-dashboard.service if paused on tty1)
cast play "rtsp://192.168.1.50:8554/cam"
cast stop
cast status
cast screenshot /tmp/snap.png

# Remote-Rendered Idle Dashboard (DAKboard / Home Assistant / Grafana / RTSP)
cast remote "http://192.168.1.10:8090/render.png?w=1920&h=1080" 60
cast remote-clear

# Internal 1080p Panel PWM Backlight Control
cast dim
cast wake
cast brightness 65

# Interactive tty1 Shell & On-Screen Framebuffer Touch Keyboard
cast terminal
dashboard stop       # Stop dashboard, switch to tty1 + start On-Screen Touch Keyboard
dashboard kbd-off    # Hide touch keyboard for full 67-row 1080p terminal
dashboard kbd-on     # Show touch keyboard on tty1
dashboard start      # Resume Layer 2 1080p Smart Display Dashboard
dashboard status     # Show systemd unit status + :8080/status JSON telemetry
```

---

## 5. Remote-Rendered Dashboard Mode (~0 RAM Web Dashboards)

Instead of running a 600+ MB Chromium browser on the Tegra 4 ARMv7 tablet, run the lightweight headless renderer from `revival-signal-box` on any homelab server, NAS, or desktop:

```bash
# On your homelab server / desktop:
TARGET_URL="http://homeassistant.local:8123/lovelace/wall" \
  python3 revival-signal-box/tools/remote-dashboard-renderer/render_server.py
```

Then point Surface 2 at the rendered 1080p PNG endpoint (or set `REVIVAL_REMOTE_DASHBOARD` in `/etc/revival/device.env`):

```bash
# Live runtime configuration (persisted to /var/lib/revival-signal-box/config.json):
cast remote "http://<homelab-ip>:8090/render.png?w=1920&h=1080" 60

# Revert to built-in 1080p clock & telemetry dashboard anytime:
cast remote-clear
```
- When `remote_url` is an HTTP PNG/JPEG URL, Surface 2 fetches and renders it onto `/dev/fb0` (both `DSI-1` and `HDMI-A-1`) with top-right `[ Sleep Screen ]` and `[ Terminal (tty1) ]` touch buttons, falling back automatically to the built-in local clock dashboard if the server goes offline.
- You can also pass an `rtsp://` or `.m3u8` URL to `cast remote <rtsp-url>` to run a continuous hardware-decoded `YU12` live camera/dashboard loop whenever idle.

---

## 6. Unified Multi-Device Fleet MCP Configuration (`mcp_revival.py`)

A single instance of `mcp/mcp_revival.py` from `dxmxzj/revival-signal-box` controls your entire display fleet — **HP Stream 7** tablets, **Intel Compute Stick**, and **Microsoft Surface 2** — over pure HTTP (`:8080`) with zero SSH keys or extra Python dependencies:

```json
{
  "mcpServers": {
    "revival-displays": {
      "command": "python3",
      "args": ["/path/to/revival-signal-box/mcp/mcp_revival.py"],
      "env": {
        "REVIVAL_DEVICES": "stream7-1=http://100.x.x.1:8080,stream7-2=http://100.x.x.2:8080,computestick=http://100.x.x.3:8080,surface2=http://100.x.x.4:8080"
      }
    }
  }
}
```

Available MCP tools for `device="surface2"`:
- `list_displays` — Poll live health and playback state across all tablets and HDMI sticks.
- `get_screen_status` — Inspect resolution (`1920x1080`), `tegra-drm` backend state, battery percentage, PWM backlight brightness, and IPs.
- `cast_stream` — Play any RTSP/HLS/HTTP stream on dual-head Tegra 4 `YU12` hardware overlays.
- `show_dashboard` — Stop playback and return to the idle or remote-rendered dashboard.
- `set_remote_dashboard` — Set or clear the server-rendered PNG / RTSP idle dashboard URL and refresh interval.
- `set_brightness` — `wake`, `dim`, or `set` (`0..100`) the Surface 2 internal 1080p panel backlight.
- `capture_screenshot` — Pull a live 1080p PNG frame directly from `/dev/fb0` for AI vision verification.
