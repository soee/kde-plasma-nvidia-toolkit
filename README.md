# NVIDIA GPU Stats for KDE Plasma

A KDE Plasma 6 widget (plasmoid) that shows live NVIDIA GPU stats — P‑state, core/memory
clocks, utilization, VRAM, temperature, power and fan — plus an optional **anti‑stutter
clock floor** you can toggle from the popup and have applied automatically on boot and after
resume from sleep.

<p align="center">
  <img src="screenshots/widget.png" alt="NVIDIA GPU Stats widget popup showing clocks, utilization, VRAM, temperature and the Reduce desktop stutter toggles" width="320">
</p>

It was built to fix a specific, common problem: on KDE Plasma (Wayland) with NVIDIA GPUs the
desktop can feel choppy/laggy — window animations stutter the first few times after the
machine has been idle or has just woken from sleep, then smooth out. The root cause is the GPU
parking its **memory clock** very low (e.g. 810 MHz) and ramping it lazily, which starves the
compositor on high‑resolution panels. Pinning a clock *floor* fixes it.

> ⚠️ Toggling persistence mode alone (the common first attempt) does **not** help. The fix is a
> graphics + memory clock floor via `nvidia-smi -lgc` / `-lmc`.

> 🛈 **Use at your own risk.** This is an independent hobby project that changes GPU clock
> behavior on your system — see the [Disclaimer](#disclaimer) below. The code was written
> largely with the help of an AI assistant; review it yourself before running it.

---

## Screenshots

The configuration window — **General** (refresh interval, GPU index, `nvidia-smi` path, panel
readout) and **Clock floor** (graphics/memory floors, meter warning/danger thresholds):

| General | Clock floor |
|:---:|:---:|
| <img src="screenshots/settings-general.png" alt="Settings — General tab" width="420"> | <img src="screenshots/settings-clock-floor.png" alt="Settings — Clock floor tab" width="420"> |

---

## Components

| Path | What it is |
|------|------------|
| `nvidia-stats-plasmoid/` | The Plasma 6 widget (pure QML — runs as your user) |
| `system/` | Privileged backend installed to system paths (root‑owned) |
| `install-clock-control.sh` | One‑time installer for the backend (`--uninstall` to remove) |
| `nvidia-mode-switch.sh` | Standalone interactive script to apply/restore the clock floor (no widget needed) |
| `reload-plasmoid.sh` | Restart plasmashell / open the widget in its own window |

The widget and the backend are intentionally **separate**: a plasmoid package is unprivileged
user QML and cannot ship root‑owned binaries, a polkit policy, or systemd units. Those must be
installed to system directories with `sudo`. The widget simply calls the backend by a fixed
path and detects whether it is installed.

---

## Requirements

- KDE Plasma 6 (tested on 6.7, Wayland)
- NVIDIA proprietary/open driver with `nvidia-smi`
- `pkexec` + a polkit authentication agent (standard on Plasma) for the toggle switches

---

## Install

### 1. The widget (monitoring)

For development the source is symlinked into Plasma's plasmoid directory:

```bash
ln -s "$PWD/nvidia-stats-plasmoid" \
      ~/.local/share/plasma/plasmoids/org.soee.nvidiastats
```

Or install it as a package:

```bash
kpackagetool6 --type Plasma/Applet --install nvidia-stats-plasmoid
```

Then add it: right‑click the desktop or panel → **Add Widgets…** → search “NVIDIA”.
Test it standalone any time with:

```bash
plasmawindowed org.soee.nvidiastats
```

### 2. The backend (clock‑floor controls) — optional

Only needed if you want the **Reduce desktop stutter** switches (Enabled / Enable on boot & resume):

```bash
sudo ./install-clock-control.sh
```

This installs (all root‑owned):

- `/usr/local/bin/nvidia-clock-control` — privileged helper
- `/etc/nvidia-clock-floor.conf` — tunable floors
- `/usr/share/polkit-1/actions/org.soee.nvidiastats.policy` — polkit action
- `/etc/systemd/system/nvidia-clock-floor.service` — applies the floor on boot
- `/usr/lib/systemd/system-sleep/nvidia-clock-floor` — re‑applies after resume

Remove everything with:

```bash
sudo ./install-clock-control.sh --uninstall
```

---

## Usage

### Widget popup

- **Stats** — P‑state, core/mem clocks, GPU/VRAM‑bus utilization, VRAM, power, temperature, fan.
- **Meter bars** turn **amber** at the warning threshold and **red** at the danger threshold.
- **Footer** — driver version and whether the open or proprietary kernel module is loaded.
- **Toggle switches** (only shown once the backend is installed):
  - **Enabled** — apply/remove the clock floor now.
  - **Enable on boot & resume** — enable/disable the systemd service so it persists.

### Configuration

Right‑click the widget → **Configure**:

- **General** — refresh interval, GPU index, `nvidia-smi` path, which value to show in the panel.
- **Clock floor** — graphics/memory floor (MHz) and the warning/danger thresholds (%).

The floors you set are passed to the helper when you apply, and the helper persists them to
`/etc/nvidia-clock-floor.conf` so the boot service and resume hook use the same values.

### Standalone script (no widget)

```bash
./nvidia-mode-switch.sh
```

An interactive menu to apply/restore the floor and show GPU status.

---

## Authentication (polkit)

The switches escalate via **pkexec + polkit** (the KDE‑native mechanism). By default the
policy prompts once and caches for ~5 minutes (`auth_admin_keep`).

To make it fully prompt‑free, edit the installed policy and set `allow_active` to `yes`:

```
/usr/share/polkit-1/actions/org.soee.nvidiastats.policy
  <allow_active>yes</allow_active>
```

---

## How the fix works

- **Graphics‑clock floor** (`nvidia-smi -lgc MIN,MAX`) — stops the GPU dropping to its lowest
  P8 state (~550 MHz) and stuttering when it has to ramp for compositing.
- **Memory‑clock floor** (`nvidia-smi -lmc MIN,MAX`) — the important one for desktop smoothness:
  keeps memory bandwidth up instead of parking at ~810 MHz and starving the compositor.

Defaults: core ≥ 1200 MHz, memory ≥ 7001 MHz (see `system/nvidia-clock-floor.conf`). The ceiling
is auto‑detected as the highest clock the driver allows locking to.

**Gaming note:** the floor never limits games (they run far above it). The lock does impose a
ceiling that can sit a few % below the card's absolute boost; for an absolutely uncapped game,
flip **Enabled** off first.

---

## Disclaimer

**Use at your own risk.** This is an independent, community-made hobby project, provided
**as-is, without warranty of any kind**. It changes your GPU's clock and power behavior via
`nvidia-smi` and installs a root-owned helper, a polkit policy, and systemd units. While it
has been written to be safe (validated inputs, easily reversible via **Enabled → off** or
`--uninstall`), the author is **not responsible** for any instability, hardware wear, data
loss, or other damage that may result. Review the scripts before running them and make sure
you understand what they do.

Much of this project's code was generated with the help of an **AI assistant** and then
reviewed and edited by a human. Treat it accordingly — read it before you trust it on your
system.

## License

MIT — see the [LICENSE](LICENSE) file.

## Trademarks

NVIDIA®, GeForce®, and RTX® are trademarks and/or registered trademarks of NVIDIA Corporation.
This project is an **independent, community‑made** tool. It is **not** affiliated with,
authorized, sponsored, or endorsed by NVIDIA Corporation. All product names, logos, and brands
are the property of their respective owners and are used here **only for identification and
descriptive purposes** (nominative use) to indicate compatibility with NVIDIA GPUs. No NVIDIA
logos or brand assets are bundled with this project.
