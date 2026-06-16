#!/usr/bin/env bash
#
# install-clock-control.sh — one-time installer for the NVIDIA clock-floor
# controls used by the GPU Stats plasmoid.
#
# Installs (root-owned, so the plasmoid can escalate safely via pkexec/polkit):
#   /usr/local/bin/nvidia-clock-control                       (privileged helper)
#   /etc/nvidia-clock-floor.conf                              (tunables)
#   /usr/share/polkit-1/actions/org.soee.nvidiastats.policy
#   /etc/systemd/system/nvidia-clock-floor.service           (boot)
#   /usr/lib/systemd/system-sleep/nvidia-clock-floor         (resume)
#
# Run:   sudo ./install-clock-control.sh
# Remove: sudo ./install-clock-control.sh --uninstall

set -eu

SRC_DIR="$(cd "$(dirname "$0")/system" && pwd)"

BIN_DST=/usr/local/bin/nvidia-clock-control
CONF_DST=/etc/nvidia-clock-floor.conf
POLICY_DST=/usr/share/polkit-1/actions/org.soee.nvidiastats.policy
SERVICE_DST=/etc/systemd/system/nvidia-clock-floor.service
SLEEP_DST=/usr/lib/systemd/system-sleep/nvidia-clock-floor

require_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "Please run with sudo:  sudo $0 ${1:-}" >&2
        exit 1
    fi
}

do_install() {
    require_root install
    echo "[*] Installing privileged helper -> $BIN_DST"
    install -o root -g root -m 0755 "$SRC_DIR/nvidia-clock-control" "$BIN_DST"

    if [ -e "$CONF_DST" ]; then
        echo "[=] Keeping existing $CONF_DST"
    else
        echo "[*] Installing config           -> $CONF_DST"
        install -o root -g root -m 0644 "$SRC_DIR/nvidia-clock-floor.conf" "$CONF_DST"
    fi

    echo "[*] Installing polkit policy     -> $POLICY_DST"
    install -o root -g root -m 0644 "$SRC_DIR/org.soee.nvidiastats.policy" "$POLICY_DST"

    echo "[*] Installing systemd service   -> $SERVICE_DST"
    install -o root -g root -m 0644 "$SRC_DIR/nvidia-clock-floor.service" "$SERVICE_DST"

    echo "[*] Installing resume hook       -> $SLEEP_DST"
    install -o root -g root -m 0755 "$SRC_DIR/nvidia-clock-floor-sleep" "$SLEEP_DST"

    echo "[*] Reloading systemd"
    systemctl daemon-reload

    echo ""
    echo "✔ Installed. Use the 'Reduce desktop stutter' switches in the plasmoid:"
    echo "    - 'Enabled'                -> applies/removes the floor now"
    echo "    - 'Enable on boot & resume'-> enables/disables the systemd service"
    echo ""
    echo "  Auth prompts once then caches (~5 min). For NO prompt, edit:"
    echo "    $POLICY_DST  ->  set <allow_active> to 'yes', then nothing else needed."
}

do_uninstall() {
    require_root --uninstall
    echo "[*] Disabling service (if enabled)"
    systemctl disable --now nvidia-clock-floor.service 2>/dev/null || true
    /usr/local/bin/nvidia-clock-control restore 2>/dev/null || true
    echo "[*] Removing files"
    rm -f "$BIN_DST" "$POLICY_DST" "$SERVICE_DST" "$SLEEP_DST"
    echo "[=] Leaving $CONF_DST in place (delete manually if desired)"
    systemctl daemon-reload
    echo "✔ Uninstalled."
}

case "${1:-}" in
    --uninstall) do_uninstall ;;
    ""|--install) do_install ;;
    -h|--help) grep '^#' "$0" | sed 's/^# \{0,1\}//' ;;
    *) echo "Unknown option: $1" >&2; echo "Try: $0 [--install|--uninstall]" >&2; exit 1 ;;
esac
