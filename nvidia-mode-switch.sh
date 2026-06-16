#!/usr/bin/env bash
#
# NVIDIA Plasma Mode Switcher (v2)
#
# Fixes the *actual* causes of choppy/laggy KDE Plasma (Wayland) on NVIDIA:
#   - GPU stuck in low power state (P8 ~550 MHz) -> stutter under composite load.
#     We pin a clock FLOOR so it can't drop that low, while keeping boost headroom.
#   - Persistence mode (kept from v1) avoids first-call latency after idle.
#
# It does NOT touch your driver, modeset, or display config.
# Everything here is fully reverted by option 2 (or a reboot).

set -eu

# --- Tunables -------------------------------------------------------------
# Clock floor in MHz. Floor stops the P8 downclock stutter. Games run far above
# it, so the floor itself never limits gaming.
#
# NOTE ON GAMING: -lgc also imposes a *ceiling*, and the highest value the driver
# lets you lock to (top of the SUPPORTED_CLOCKS list) can sit a little below the
# card's opportunistic boost max (clocks.max.gr). So while stable mode is active,
# peak in-game boost may be capped a few %. If you want the absolute max for a
# GPU-bound game, run option 2 first (fully unlocks), then re-enable afterwards.
GPU_CLOCK_MIN="${GPU_CLOCK_MIN:-1200}"
GPU_INDEX="${GPU_INDEX:-0}"

# Memory-clock floor in MHz. THIS is the big one for desktop smoothness: the GPU
# parks memory at 810 MHz at idle/after resume, starving the compositor on a
# high-res panel. We floor it well above that while still allowing full speed
# under load. 7001 is a sane middle step; set to your max for absolute headroom.
GPU_MEM_CLOCK_MIN="${GPU_MEM_CLOCK_MIN:-7001}"

# Highest clock the driver actually allows locking to (auto-detected so we never
# over-cap or feed nvidia-smi an out-of-range value). Falls back to clocks.max.gr.
detect_max_lock_clock() {
    local m
    m=$(nvidia-smi -q -d SUPPORTED_CLOCKS -i "$GPU_INDEX" 2>/dev/null \
        | awk '/Graphics/{print $(NF-1)}' | sort -nr | head -1)
    if [ -z "$m" ]; then
        m=$(nvidia-smi --query-gpu=clocks.max.gr --format=csv,noheader,nounits -i "$GPU_INDEX" 2>/dev/null)
    fi
    echo "$m"
}

# Highest lockable MEMORY clock (auto-detected, e.g. 15001 on GDDR7).
detect_max_mem_clock() {
    nvidia-smi -q -d SUPPORTED_CLOCKS -i "$GPU_INDEX" 2>/dev/null \
        | awk '/Memory/{print $(NF-1)}' | sort -nr | head -1
}
# -------------------------------------------------------------------------

require_nvidia_smi() {
    if ! command -v nvidia-smi >/dev/null 2>&1; then
        echo "ERROR: nvidia-smi not found. Is the NVIDIA driver installed?" >&2
        exit 1
    fi
}

show_status() {
    echo ""
    echo "Current GPU state:"
    nvidia-smi --query-gpu=name,pstate,clocks.gr,clocks.max.gr,power.draw,temperature.gpu \
        --format=csv -i "$GPU_INDEX"
}

enable_stable() {
    echo ""
    echo "[+] Enabling stable desktop mode..."

    # Keep the driver resident (avoids latency spikes after idle).
    sudo nvidia-smi -pm 1 -i "$GPU_INDEX"

    # Graphics-clock floor: stops the P8 (~550 MHz) downclock stutter.
    local max_clock max_mem
    max_clock="$(detect_max_lock_clock)"
    sudo nvidia-smi -lgc "${GPU_CLOCK_MIN},${max_clock}" -i "$GPU_INDEX"

    # Memory-clock floor: the real desktop-smoothness fix. Stops the GPU from
    # parking memory at 810 MHz and starving compositing on a high-res panel.
    max_mem="$(detect_max_mem_clock)"
    if [ -n "$max_mem" ]; then
        sudo nvidia-smi -lmc "${GPU_MEM_CLOCK_MIN},${max_mem}" -i "$GPU_INDEX"
    fi

    echo ""
    echo "✔ Stable mode enabled."
    echo "  - Persistence mode: ON"
    echo "  - GPU clock floor : ${GPU_CLOCK_MIN} MHz (locked ceiling ${max_clock} MHz)"
    echo "  - Mem clock floor : ${GPU_MEM_CLOCK_MIN} MHz (ceiling ${max_mem:-n/a} MHz)"
    echo ""
    echo "Notes:"
    echo "  - Slightly higher idle power/temp is expected (you have lots of headroom)."
    echo "  - Peak in-game boost is capped at the locked ceiling. For a GPU-bound"
    echo "    game wanting absolute max, run option 2 first, then re-enable after."
    echo "  - This does NOT persist across reboot. Re-run after boot, or wire it"
    echo "    into a systemd service if you want it permanent."
    show_status
}

restore_defaults() {
    echo ""
    echo "[+] Restoring NVIDIA default behavior..."

    # Reset graphics + memory clocks back to driver-managed (auto) behavior.
    sudo nvidia-smi -rgc -i "$GPU_INDEX" || true
    sudo nvidia-smi -rmc -i "$GPU_INDEX" || true
    sudo nvidia-smi -pm 0 -i "$GPU_INDEX" || true

    echo ""
    echo "✔ Defaults restored (clocks auto-managed, persistence off)."
    show_status
}

require_nvidia_smi

echo "=============================="
echo " NVIDIA Plasma Mode Switcher"
echo "=============================="
echo ""
echo "1) Enable Stable Desktop Mode (clock floor + persistence)"
echo "2) Restore Default NVIDIA Behavior"
echo "3) Show current GPU status"
echo "4) Exit"
echo ""

read -rp "Select option [1-4]: " choice

case "$choice" in
    1) enable_stable ;;
    2) restore_defaults ;;
    3) show_status ;;
    4) echo "Exiting."; exit 0 ;;
    *) echo "Invalid option."; exit 1 ;;
esac