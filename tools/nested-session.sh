#!/bin/bash
# Run the script in a throwaway nested KWin, isolated from the real session.
#
#   tools/nested-session.sh              # windowed nested KWin to click around in
#   tools/nested-session.sh --virtual    # headless smoke test (virtual backend)
#   OUTPUTS=2 tools/nested-session.sh    # two outputs
#   STRATEGY=desktop tools/nested-session.sh --virtual   # hidden-desktop strategy
#   GROUP=1 tools/nested-session.sh --virtual            # similar-app grouping
#
# The nested session writes a test config (StripWidth=220, chosen hiding
# strategy), opens three KWrite windows, loads the script and runs probes that
# check from inside KWin that only one stage is visible, that focusing a hidden
# window switches stages and that the strip window exists with the configured
# width. In --virtual mode the script exits non-zero if a probe fails.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
# Short path: Wayland socket paths max out at 108 bytes.
work=$(mktemp -d /tmp/ksm-nested.XXXXXX)
mkdir -p "$work"/{config,data,cache,run}
chmod 700 "$work/run"

STRATEGY=${STRATEGY:-minimize}
STRIP_WIDTH=220
STRATEGY_ID=0
# A fresh nested session has one virtual desktop; the desktop strategy adds one.
EXPECT_DESKTOPS=1
if [[ $STRATEGY == desktop ]]; then
    STRATEGY_ID=1
    EXPECT_DESKTOPS=2
fi

backend=()
virtual=0
[[ ${1:-} == --virtual ]] && { backend=(--virtual); virtual=1; }

GROUP=${GROUP:-0}

# Isolated KWin config for the script (module's config group is [Script-kstage]).
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key StripWidth "$STRIP_WIDTH"
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key HidingStrategy "$STRATEGY_ID"
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key MaxVisibleStages 6
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key StripPosition "${STRIP_POSITION:-0}"
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key TileRotation "${TILE_ROTATION:-25}"
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key TileShadow "${TILE_SHADOW:-0}"
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key WindowCountStyle "${WINDOW_COUNT_STYLE:-0}"
# The standard probes open three KWrite windows and expect three separate
# stages, so similar-app grouping is turned off unless GROUP=1 exercises it.
XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key GroupByClass "$([[ $GROUP == 1 ]] && echo true || echo false)"

probe_header() {
    cat <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function strip() { return workspace.windowList().find(w => name(w) === "KStage Strip"); }
function deskNames(w) { return w.desktops ? w.desktops.map(d => d.name).join("+") : "-"; }
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
function stripWidthOk() {
    const s = strip();
    return !!s && Math.abs(s.frameGeometry.width - __WIDTH__) <= 1;
}
EOF
}

# Probe A (registered before the script starts): inspect the initial state and
# ask KWin to focus the window named three.txt.
{
    probe_header
    cat <<'EOF'
const ks = kwrites();
for (const w of workspace.windowList()) {
    if (!w.normalWindow) continue;
    print("PROBE window | " + name(w) + " minimized=" + w.minimized + " class=" + (w.resourceClass || "-") +
          " geom=" + Math.round(w.frameGeometry.x) + "," + Math.round(w.frameGeometry.y) + "," +
          Math.round(w.frameGeometry.width) + "x" + Math.round(w.frameGeometry.height) + " desktops=" + deskNames(w));
}
const s = strip();
print("PROBE strip | " + (s ? ("present width=" + Math.round(s.frameGeometry.width) + " height=" + Math.round(s.frameGeometry.height)) : "missing"));
print("PROBE desktops | " + workspace.desktops.map(d => d.name).join(", "));
const visible = ks.filter(w => !w.minimized && onNormal(w));
print("PROBE initial-visible=" + visible.length + " [" + visible.map(name).join(", ") + "]");
if (ks.length !== 3) print("PROBE FAIL expected 3 kwrite windows, got " + ks.length);
else if (visible.length !== 1) print("PROBE FAIL expected 1 visible kwrite, got " + visible.length);
else if (!stripWidthOk()) print("PROBE FAIL strip window missing or wrong width (expected __WIDTH__)");
else if (workspace.desktops.length !== __DESKTOPS__) print("PROBE FAIL expected __DESKTOPS__ desktops, got " + workspace.desktops.length);
else print("PROBE PASS initial");
const three = ks.find(w => name(w).indexOf("three.txt") >= 0);
if (three) { print("PROBE focus | " + name(three)); workspace.activeWindow = three; }
else print("PROBE FAIL three.txt window not found");
EOF
} | sed "s/__WIDTH__/$STRIP_WIDTH/g; s/__DESKTOPS__/$EXPECT_DESKTOPS/g" > "$work/probeA.js"

# Probe B: focus one.txt, which lives in a hidden stage.
{
    probe_header
    cat <<'EOF'
const one = kwrites().find(w => name(w).indexOf("one.txt") >= 0);
if (one) { print("PROBE focus | " + name(one)); workspace.activeWindow = one; }
else print("PROBE FAIL one.txt window not found");
EOF
} > "$work/probeB.js"

# GROUP=1: with similar-app grouping on, the three KWrite windows share one
# stage and all stay visible together instead of only one at a time.
if [[ $GROUP == 1 ]]; then
    {
        probe_header
        cat <<'EOF'
const ks = kwrites();
const visible = ks.filter(w => !w.minimized && onNormal(w));
for (const w of ks)
    print("PROBE group-window | " + name(w) + " minimized=" + w.minimized + " on-normal=" + onNormal(w));
print("PROBE group initial-visible=" + visible.length + " [" + visible.map(name).join(", ") + "]");
if (ks.length !== 3) print("PROBE FAIL group initial: expected 3 kwrite windows, got " + ks.length);
else if (visible.length !== 3) print("PROBE FAIL group initial: expected all 3 kwrite windows visible in one stage, got " + visible.length);
// With everything in one visible stage the hidden desktop may never be needed.
else if (workspace.desktops.length < 1 || workspace.desktops.length > __DESKTOPS__) print("PROBE FAIL group initial: expected 1-__DESKTOPS__ desktops, got " + workspace.desktops.length);
else print("PROBE PASS initial | 3 kwrite windows grouped into one stage and visible together");
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
if (one) { print("PROBE focus | " + name(one)); workspace.activeWindow = one; }
else print("PROBE FAIL one.txt window not found");
EOF
    } | sed "s/__DESKTOPS__/$EXPECT_DESKTOPS/g" > "$work/probeA.js"
    {
        probe_header
        cat <<'EOF'
const two = kwrites().find(w => name(w).indexOf("two.txt") >= 0);
if (two) { print("PROBE focus | " + name(two)); workspace.activeWindow = two; }
else print("PROBE FAIL two.txt window not found");
EOF
    } > "$work/probeB.js"
    {
        probe_header
        cat <<'EOF'
const ks = kwrites();
const visible = ks.filter(w => !w.minimized && onNormal(w));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
if (ks.length !== 3 || visible.length !== 3) print("PROBE FAIL group switch: expected all 3 kwrite windows visible, got " + visible.length + " [" + visible.map(name).join(", ") + "]");
else if (!one || one.minimized) print("PROBE FAIL group switch: one.txt not visible");
else print("PROBE PASS switch | all 3 kwrite windows stayed visible after focusing two.txt");
EOF
    } > "$work/probeC.js"
else
# Probe C: one.txt must now be the only visible window and the previous stage
# must be hidden again.
{
    probe_header
    cat <<'EOF'
const ks = kwrites();
const visible = ks.filter(w => !w.minimized && onNormal(w));
for (const w of ks)
    print("PROBE after-switch | " + name(w) + " minimized=" + w.minimized + " on-normal=" + onNormal(w) + " desktops=" + deskNames(w));
const hiddenDesk = workspace.desktops.find(d => d.name === "KStage (hidden)");
print("PROBE after-switch visible=" + visible.length + " hidden-desktop=" + (hiddenDesk ? "present" : "absent"));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const three = ks.find(w => name(w).indexOf("three.txt") >= 0);
if (visible.length !== 1 || !one || visible[0] !== one) print("PROBE FAIL active stage is not one.txt");
else if (!three || (!three.minimized && onNormal(three))) print("PROBE FAIL previous stage (three.txt) still visible");
else if (!stripWidthOk()) print("PROBE FAIL strip missing or wrong width after switch");
else print("PROBE PASS switch");
EOF
} | sed "s/__WIDTH__/$STRIP_WIDTH/g" > "$work/probeC.js"
fi

# Probes D/E/F (only with OVERLAP=1): a maximized window covers the strip
# column (MaximizedPolicy=2 lets it overlap), so the strip slides away to its
# 2 px handle; once the window is unmaximized it slides back.
# (Imperative KWin scripts have no Qt.rect, so we drive this via maximize.)
OVERLAP=${OVERLAP:-0}
if [[ $OVERLAP == 1 ]]; then
    XDG_CONFIG_HOME="$work/config" kwriteconfig6 --file kwinrc --group "Script-kstage" --key MaximizedPolicy 2
    cat > "$work/probeD.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
const w = workspace.windowList().find(w => w.normalWindow && name(w).indexOf("one.txt") >= 0);
if (w) { w.setMaximize(true, true); print("PROBE move | maximizing one.txt over the strip"); }
else print("PROBE FAIL one.txt not found for overlap test");
EOF
    cat > "$work/probeE.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function strip() { return workspace.windowList().find(w => name(w) === "KStage Strip"); }
const s = strip();
const over = workspace.windowList().find(w => w.normalWindow && name(w).indexOf("one.txt") >= 0);
if (over) print("PROBE overlap | one.txt geom=" + Math.round(over.frameGeometry.x) + "," + Math.round(over.frameGeometry.y) + "," +
    Math.round(over.frameGeometry.width) + "x" + Math.round(over.frameGeometry.height) + " minimized=" + over.minimized);
const width = s ? Math.round(s.frameGeometry.width) : -1;
print("PROBE overlap | strip width over covered strip=" + width);
if (width > 0 && width <= 3) print("PROBE PASS overlap-hide");
else print("PROBE FAIL strip did not slide away (width " + width + ")");
const w = workspace.windowList().find(w => w.normalWindow && name(w).indexOf("one.txt") >= 0);
if (w) { w.setMaximize(false, false); print("PROBE move | unmaximizing one.txt clear of strip"); }
EOF
    cat > "$work/probeF.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function strip() { return workspace.windowList().find(w => name(w) === "KStage Strip"); }
const s = strip();
const width = s ? Math.round(s.frameGeometry.width) : -1;
print("PROBE overlap | strip width after moving window clear=" + width);
if (Math.abs(width - __WIDTH__) <= 1) print("PROBE PASS overlap-restore");
else print("PROBE FAIL strip did not come back (width " + width + ")");
EOF
    sed -i "s/__WIDTH__/$STRIP_WIDTH/g" "$work/probeF.js"
fi
# Probes G..M (only with MINIMIZE=1): the user minimizes the shown window.
# The next stage must come up; restoring the minimized window from the taskbar
# must switch back to its stage; minimizing every shown window one after the
# other must leave the desktop empty instead of popping earlier ones back up.
MINIMIZE=${MINIMIZE:-0}
if [[ $MINIMIZE == 1 ]]; then
    cat > "$work/probeG.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
const w = workspace.activeWindow;
if (w) { print("PROBE minimize | " + name(w)); w.minimized = true; }
else print("PROBE FAIL no active window to minimize");
EOF
    cat > "$work/probeH.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
const ks = kwrites();
const vis = ks.filter(w => !w.minimized && onNormal(w));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
for (const w of ks) print("PROBE minimize-state | " + name(w) + " minimized=" + w.minimized);
if (vis.length !== 1) print("PROBE FAIL after minimizing expected 1 visible kwrite, got " + vis.length + " [" + vis.map(name).join(", ") + "]");
else if (!one || !one.minimized) print("PROBE FAIL one.txt was not minimized");
else if (vis[0] === one) print("PROBE FAIL one.txt still visible after minimize");
else {
    print("PROBE PASS minimize-fallthrough | now showing " + name(vis[0]));
    one.minimized = false; // taskbar restore of the minimized window
    print("PROBE restore | " + name(one) + " via taskbar");
}
EOF
    cat > "$work/probeI.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
const ks = kwrites();
const vis = ks.filter(w => !w.minimized && onNormal(w));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const others = ks.filter(w => w !== one);
if (vis.length === 1 && vis[0] === one && !one.minimized && others.every(w => w.minimized || !onNormal(w)))
    print("PROBE PASS minimize-restore");
else
    print("PROBE FAIL after taskbar restore expected only one.txt visible, got [" + vis.map(name).join(", ") + "]");
EOF
    cat > "$work/probeJ.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
const w = workspace.activeWindow;
if (w) { print("PROBE minimize | " + name(w)); w.minimized = true; }
else print("PROBE FAIL no active window to minimize (J)");
EOF
    cat > "$work/probeK.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
const ks = kwrites();
const vis = ks.filter(w => !w.minimized && onNormal(w));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
if (vis.length !== 1 || vis[0] === one) {
    print("PROBE FAIL second minimize expected another stage, visible=[" + vis.map(name).join(", ") + "]");
} else {
    print("PROBE minimize | " + name(vis[0]) + " (second shown window)");
    vis[0].minimized = true;
}
EOF
    cat > "$work/probeL.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
const ks = kwrites();
const vis = ks.filter(w => !w.minimized && onNormal(w));
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
if (vis.length !== 1 || vis[0] === one) {
    print("PROBE FAIL third minimize expected the last stage, visible=[" + vis.map(name).join(", ") + "]");
} else {
    print("PROBE minimize | " + name(vis[0]) + " (third shown window)");
    vis[0].minimized = true;
}
EOF
    cat > "$work/probeM.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() {
    return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0);
}
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
const ks = kwrites();
const vis = ks.filter(w => !w.minimized && onNormal(w));
if (vis.length === 0) print("PROBE PASS minimize-sequential");
else print("PROBE FAIL after minimizing every stage expected 0 visible, got [" + vis.map(name).join(", ") + "]");
EOF
fi
# Probes N..S (only with MERGE=1): dragging a strip thumbnail onto the shown
# stage. There is no pointer tool in the nested session, so a test-only
# shortcut is injected into a throwaway copy of the package; it merges the top
# strip stage into the shown one, which is what dropping the thumbnail does.
#   N  a dragged, plugin-hidden window is visible and focused right away
#   O  the user minimizes the active window by hand (it splits into the strip)
#   P  dragging that hand-minimized tile back in shows it right away
#   Q/R/S  switching away and back keeps both members of the merged stage shown
MERGE=${MERGE:-0}
pkg_dir="$here/package"
if [[ $MERGE == 1 ]]; then
    cp -r "$here/package" "$work/pkg"
    python3 - "$work/pkg/contents/ui/main.qml" <<'PY'
import sys
path = sys.argv[1]
src = open(path).read()
hook = '''    // Injected by tools/nested-session.sh MERGE=1: test hook to drive
    // drag-to-merge without a pointer.
    ShortcutHandler {
        name: "KStage Test: Merge Top Strip Stage"
        text: "Test hook: merge the top strip stage into the shown stage"
        sequence: "Meta+Alt+M"
        onActivated: {
            if (!root.manager) return;
            const list = root.manager.stripStages(root.activeOutputName());
            console.info("[merge-test] strip tiles before merge=" + list.length);
            if (list.length) root.manager.mergeIntoActive(list[0].id);
        }
    }

'''
marker = '    Instantiator {'
if 'Merge Top Strip Stage' not in src:
    assert marker in src, 'main.qml marker not found'
    open(path, 'w').write(src.replace(marker, hook + marker, 1))
PY
    pkg_dir="$work/pkg"
    cat > "$work/probeN.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() { return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0); }
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
function shown(w) { return !w.minimized && onNormal(w); }
const ks = kwrites();
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const two = ks.find(w => name(w).indexOf("two.txt") >= 0);
const three = ks.find(w => name(w).indexOf("three.txt") >= 0);
const shownNames = ks.filter(shown).map(name);
print("PROBE merge-show | shown=[" + shownNames.join(", ") + "] active=" + (workspace.activeWindow ? name(workspace.activeWindow) : "none"));
if (!one || !two || !three) print("PROBE FAIL merge-show: windows missing");
else if (shownNames.length !== 2 || !shown(one) || !shown(three) || shown(two)) print("PROBE FAIL merge-show: expected one.txt+three.txt visible, got [" + shownNames.join(", ") + "]");
else if (workspace.activeWindow !== three) print("PROBE FAIL merge-show: dragged window is not focused/raised (active=" + (workspace.activeWindow ? name(workspace.activeWindow) : "none") + ")");
else print("PROBE PASS merge-show | now showing three.txt with one.txt");
EOF
    cat > "$work/probeO.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
const w = workspace.activeWindow;
if (w) { print("PROBE merge-minimize | " + name(w)); w.minimized = true; }
else print("PROBE FAIL merge-minimize: no active window");
EOF
    cat > "$work/probeP.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() { return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0); }
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
function shown(w) { return !w.minimized && onNormal(w); }
const ks = kwrites();
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const two = ks.find(w => name(w).indexOf("two.txt") >= 0);
const three = ks.find(w => name(w).indexOf("three.txt") >= 0);
const shownNames = ks.filter(shown).map(name);
print("PROBE merge-hand-minimized | shown=[" + shownNames.join(", ") + "] active=" + (workspace.activeWindow ? name(workspace.activeWindow) : "none"));
if (!one || !two || !three) print("PROBE FAIL merge-hand-minimized: windows missing");
else if (shownNames.length !== 2 || !shown(one) || !shown(three) || shown(two)) print("PROBE FAIL merge-hand-minimized: expected one.txt+three.txt visible, got [" + shownNames.join(", ") + "]");
else if (workspace.activeWindow !== three) print("PROBE FAIL merge-hand-minimized: dragged window is not focused/raised (active=" + (workspace.activeWindow ? name(workspace.activeWindow) : "none") + ")");
else print("PROBE PASS merge-hand-minimized | restored three.txt with one.txt");
EOF
    cat > "$work/probeQ.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
const two = workspace.windowList().find(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0 && name(w).indexOf("two.txt") >= 0);
if (two) { print("PROBE merge-switch | focusing " + name(two)); workspace.activeWindow = two; }
else print("PROBE FAIL merge-switch: two.txt not found");
EOF
    cat > "$work/probeR.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() { return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0); }
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
function shown(w) { return !w.minimized && onNormal(w); }
const ks = kwrites();
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const two = ks.find(w => name(w).indexOf("two.txt") >= 0);
const shownNames = ks.filter(shown).map(name);
if (shownNames.length !== 1 || !shown(two)) print("PROBE FAIL merge-switch: expected only two.txt shown, got [" + shownNames.join(", ") + "]");
else { print("PROBE merge-switch | away, showing " + name(two)); if (one) workspace.activeWindow = one; }
EOF
    cat > "$work/probeS.js" <<'EOF'
function name(w) { return w.captionNormal || w.caption || ""; }
function kwrites() { return workspace.windowList().filter(w => w.normalWindow && (w.resourceClass || "").indexOf("kwrite") >= 0); }
function onNormal(w) { return !w.desktops || w.desktops.every(d => d.name !== "KStage (hidden)"); }
function shown(w) { return !w.minimized && onNormal(w); }
const ks = kwrites();
const one = ks.find(w => name(w).indexOf("one.txt") >= 0);
const two = ks.find(w => name(w).indexOf("two.txt") >= 0);
const three = ks.find(w => name(w).indexOf("three.txt") >= 0);
const shownNames = ks.filter(shown).map(name);
if (shownNames.length === 2 && shown(one) && shown(three) && !shown(two)) print("PROBE PASS merge-switch");
else print("PROBE FAIL merge-switch: expected one.txt+three.txt back, got [" + shownNames.join(", ") + "]");
EOF
fi
PROBES="A B C"
[[ $OVERLAP == 1 ]] && PROBES="$PROBES D E F"
[[ $MINIMIZE == 1 ]] && PROBES="$PROBES G H I J K L M"
ALL_PROBES="$PROBES"
[[ $MERGE == 1 ]] && ALL_PROBES="$ALL_PROBES N O P Q R S"

cat > "$work/session.sh" <<EOF
#!/bin/bash
export WAYLAND_DISPLAY=ksm-nested QT_QPA_PLATFORM=wayland
export QT_FORCE_STDERR_LOGGING=1
sleep 2
for n in one two three; do
    kwrite "$work/\$n.txt" >/dev/null 2>&1 &
    sleep 1.5
done
sleep 1
# Load the probes first (imperative scripts), then the script under test.
for p in $ALL_PROBES; do
    pid=\$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$work/probe\$p.js" probe\$p)
    echo "\$pid" > "$work/probe\$p.pid"
done
id=\$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadDeclarativeScript "$pkg_dir/contents/ui/main.qml" kstage)
qdbus6 org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script.run >/dev/null
sleep 2
if [[ $virtual == 1 ]]; then
    run_probe() {
        local pid=\$(cat "$work/probe\$1.pid")
        qdbus6 org.kde.KWin /Scripting/Script\$pid org.kde.kwin.Script.run >/dev/null
    }
    invoke_merge() {
        qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut "KStage Test: Merge Top Strip Stage" >/dev/null 2>&1 || echo "PROBE FAIL could not invoke merge shortcut"
    }
    for p in $PROBES; do
        run_probe "\$p"
        sleep 1.5
    done
    if [[ $MERGE == 1 ]]; then
        invoke_merge; sleep 1.5
        run_probe N; sleep 1.5
        run_probe O; sleep 1.5
        invoke_merge; sleep 1.5
        run_probe P; sleep 1.5
        run_probe Q; sleep 1.5
        run_probe R; sleep 1.5
        run_probe S; sleep 1.5
    fi
    grep -i "kstage" "$work/config/kglobalshortcutsrc" 2>/dev/null | sed 's/^/PROBE shortcut | /' || true
    if [[ -n "${SHOT_FILE:-}" ]]; then
        spectacle -b -n -o "${SHOT_FILE:-}" >/dev/null 2>&1 || true
        sleep 1
    fi
    exit 0
fi
wait
EOF
chmod +x "$work/session.sh"

log="$work/output.log"
set +e
env -i LANG=C.UTF-8 HOME="$HOME" PATH="$PATH" USER="$USER" \
    XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" \
    XDG_CACHE_HOME="$work/cache" XDG_RUNTIME_DIR="$work/run" \
    WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-}" \
    QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_RULES="js=true;qml=true" \
    dbus-run-session -- kwin_wayland "${backend[@]}" --output-count "${OUTPUTS:-1}" \
        --socket ksm-nested --width 1600 --height 900 \
        --exit-with-session "$work/session.sh" > "$log" 2>&1
kwin_status=$?
set -e
[[ -n "${DUMP_LOG:-}" ]] && cp "$log" "$DUMP_LOG"
grep -E 'PROBE|kstage|merge-test|main\.qml|Strip\.qml|StageTile\.qml|\.mjs|QQmlExpression|ReferenceError|TypeError|SyntaxError|ASSERT' "$log" || true

if [[ $virtual == 1 ]]; then
    ok=1
    grep -q 'PROBE FAIL' "$log" && ok=0
    grep -q 'PROBE PASS initial' "$log" || ok=0
    grep -q 'PROBE PASS switch' "$log" || ok=0
    if [[ $OVERLAP == 1 ]]; then
        grep -q 'PROBE PASS overlap-hide' "$log" || ok=0
        grep -q 'PROBE PASS overlap-restore' "$log" || ok=0
    fi
    if [[ $MINIMIZE == 1 ]]; then
        grep -q 'PROBE PASS minimize-fallthrough' "$log" || ok=0
        grep -q 'PROBE PASS minimize-restore' "$log" || ok=0
        grep -q 'PROBE PASS minimize-sequential' "$log" || ok=0
    fi
    if [[ $MERGE == 1 ]]; then
        grep -q 'PROBE PASS merge-show' "$log" || ok=0
        grep -q 'PROBE PASS merge-hand-minimized' "$log" || ok=0
        grep -q 'PROBE PASS merge-switch' "$log" || ok=0
    fi
    if [[ $ok != 1 ]]; then
        echo "nested-session: FAILED (kwin exit $kwin_status)" >&2
        rm -rf "$work"
        exit 1
    fi
    echo "nested-session: OK (strategy=$STRATEGY, overlap=$OVERLAP, minimize=$MINIMIZE, merge=$MERGE, group=$GROUP, kwin exit $kwin_status)"
fi
rm -rf "$work"
