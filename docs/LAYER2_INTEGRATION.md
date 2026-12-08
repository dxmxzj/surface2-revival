# Layer 2 (`revival-signal-box`) Integration on Surface 2 (`v2-layered`)

> [!NOTE]
> The **`main`** branch preserves the original standalone `surface2_smart_receiver.py` appliance untouched.
> This **`v2-layered`** branch retains 100% of Surface 2's Tegra 114 Layer 1 kernel/DTB, HDMI SOR PHY, Wi-Fi, USB installer, and `tty1` Touch Keyboard fixes while delegating the display control plane to **[`dxmxzj/revival-signal-box`](https://github.com/dxmxzj/revival-signal-box)**.

## Why Native Mode (`tegra-drm` Backend) Instead of Podman on Surface 2?
Unlike the `x86_64` Debian mainline kernels on the **HP Stream 7** and **Intel Compute Stick**, the Surface 2 boots a custom static `5.17.0-rc3` 32-bit `armhf` kernel (`boot.efi`) lacking `CONFIG_TUN` and container namespace options, and drives video via direct Tegra 4 hardware `YU12` DRM overlay planes (`Plane 42` HDMI + `Plane 76` DSI) plus `/dev/fb0`.

Running `revival-signal-box` via `install-native.sh` with `REVIVAL_BACKEND=tegra-drm` gives Surface 2:
- Identical `:8080` Web UI & REST API (`/play`, `/stop`, `/status`, `/screenshot`, `/brightness`, `/dashboard-config`, `/terminal`)
- **Remote-Rendered Dashboard Mode** (`cast remote "http://homelab:8090/render.png?w=1920&h=1080" 60`)
- **Unified Fleet MCP Server** (`mcp_revival.py`) managing Surface 2 alongside your HP Stream 7 tablets and Compute Stick.

## Upgrade Command on an Existing Surface 2

```bash
git clone -b v2-layered https://github.com/dxmxzj/surface2-revival.git
cd surface2-revival
sudo ./scripts/install-layer2.sh --name "Surface2-1"
```
