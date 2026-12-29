#!/bin/bash
# Install or upgrade the Stage Manager KWin script for the current user and
# enable it in the running Plasma session.
#
#   scripts/install.sh               install/upgrade and enable
#   scripts/install.sh --no-enable   install/upgrade only
#   scripts/install.sh --no-restart  do not run `qdbus6 ... reconfigure`
#                                    (also: SKIP_RESTART=1)
#
# After upgrading an already running script, log out and back in: KWin keeps
# compiled QML in memory for the lifetime of the process.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
pkg="$here/package"
id=kwin-stage-manager

enable=1
reconfigure=1
for arg in "$@"; do
    case "$arg" in
        --no-enable) enable=0 ;;
        --no-restart) reconfigure=0 ;;
        -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done
[[ ${SKIP_RESTART:-0} == 1 ]] && reconfigure=0

if ! command -v kpackagetool6 >/dev/null; then
    echo "kpackagetool6 not found (install plasma-sdk / kpackage)" >&2
    exit 1
fi

if kpackagetool6 --type=KWin/Script --show "$id" >/dev/null 2>&1; then
    echo "Upgrading $id..."
    kpackagetool6 --type=KWin/Script -u "$pkg"
else
    echo "Installing $id..."
    kpackagetool6 --type=KWin/Script -i "$pkg"
fi

if [[ $enable == 1 ]]; then
    if ! command -v kwriteconfig6 >/dev/null || ! command -v qdbus6 >/dev/null; then
        echo "kwriteconfig6/qdbus6 not found; enable '$id' manually under System Settings > Window Management > KWin Scripts" >&2
        exit 0
    fi
    kwriteconfig6 --file kwinrc --group Plugins --key "${id}Enabled" true
    if [[ $reconfigure == 1 ]] && qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1; then
        sleep 1
        loaded=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded "$id" 2>/dev/null || echo "unknown")
        echo "Enabled $id (isScriptLoaded=$loaded)."
        if [[ $loaded != "true" ]]; then
            echo "Note: KWin did not report it loaded yet; check System Settings > Window Management > KWin Scripts." >&2
        fi
    else
        echo "Enabled $id in kwinrc; it will load on the next KWin start (or reload it manually)."
    fi
else
    echo "Installed $id. Enable it under System Settings > Window Management > KWin Scripts."
fi
echo "After upgrading a running copy, log out and back in to pick up the new code."
