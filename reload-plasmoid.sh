#!/usr/bin/env bash
#
# reload-plasmoid.sh — restart Plasma shell so panel/desktop widgets pick up
# edited QML. Useful while developing the NVIDIA GPU Stats plasmoid, whose
# source is symlinked into ~/.local/share/plasma/plasmoids/.
#
# Usage:
#   ./reload-plasmoid.sh            # restart plasmashell
#   ./reload-plasmoid.sh --cache    # also clear the QML/theme cache first
#   ./reload-plasmoid.sh --window   # just open the plasmoid in its own window
#
# Your apps, windows and session are untouched — only the Plasma shell reloads.

set -eu

APPLET_ID="org.soee.nvidiastats"

# Resolve kstart / kquitapp across distros (Plasma 6 ships the unsuffixed names,
# some distros keep the *6 variants).
KQUIT="$(command -v kquitapp6 || command -v kquitapp5 || true)"
KSTART="$(command -v kstart || command -v kstart6 || true)"

clear_cache() {
    echo "[*] Clearing Plasma cache..."
    rm -rf "${HOME}/.cache/plasmashell" "${HOME}/.cache/plasma_theme"* 2>/dev/null || true
    # Force a fresh service/applet scan.
    command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
}

reload_shell() {
    if [ -z "$KSTART" ]; then
        echo "ERROR: kstart not found — cannot restart plasmashell." >&2
        exit 1
    fi
    echo "[*] Restarting plasmashell..."
    if [ -n "$KQUIT" ]; then
        "$KQUIT" plasmashell 2>/dev/null || true
    else
        # Fallback if kquitapp is unavailable.
        killall plasmashell 2>/dev/null || true
    fi
    sleep 1
    # Launch detached so it survives this script exiting.
    setsid "$KSTART" plasmashell >/dev/null 2>&1 < /dev/null &
    echo "[+] plasmashell restarted. Widgets reload with the latest QML."
}

open_window() {
    if ! command -v plasmawindowed >/dev/null 2>&1; then
        echo "ERROR: plasmawindowed not found (install plasma-workspace)." >&2
        exit 1
    fi
    echo "[*] Opening ${APPLET_ID} in a standalone window..."
    setsid plasmawindowed "$APPLET_ID" >/dev/null 2>&1 < /dev/null &
    echo "[+] Window launched (no shell restart needed)."
}

case "${1:-}" in
    --window) open_window ;;
    --cache)  clear_cache; reload_shell ;;
    "" )      reload_shell ;;
    -h|--help)
        grep '^#' "$0" | sed 's/^# \{0,1\}//'
        ;;
    *)
        echo "Unknown option: $1" >&2
        echo "Try: $0 [--cache|--window|--help]" >&2
        exit 1
        ;;
esac
