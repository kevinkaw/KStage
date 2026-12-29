#!/bin/bash
# Disable and uninstall the Stage Manager KWin script.
#
#   scripts/uninstall.sh           disable, unload and remove the package
#   scripts/uninstall.sh --purge   also remove saved group memory
#                                  (~/.config/kwin-stage-managerrc)
#
# Disabling restores every window the script hid.
set -euo pipefail

id=kwin-stage-manager
purge=0
for arg in "$@"; do
    case "$arg" in
        --purge) purge=1 ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

if command -v kwriteconfig6 >/dev/null && command -v qdbus6 >/dev/null; then
    # Turn it off first so Component.onDestruction restores hidden windows.
    kwriteconfig6 --file kwinrc --group Plugins --key "${id}Enabled" false
    qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
    sleep 1
    qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$id" >/dev/null 2>&1 || true
fi

if command -v kpackagetool6 >/dev/null && kpackagetool6 --type=KWin/Script --show "$id" >/dev/null 2>&1; then
    kpackagetool6 --type=KWin/Script -r "$id"
    echo "Removed $id."
else
    echo "$id is not installed."
fi

if [[ $purge == 1 ]]; then
    rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/kwin-stage-managerrc"
    echo "Removed saved group memory."
fi
