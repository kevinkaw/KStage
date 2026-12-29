# Stage Manager for KDE Plasma 6

A macOS-style Stage Manager for KDE Plasma 6 / KWin 6 on Wayland, packaged as a
declarative KWin script.

Windows are split into **stages** (groups). Only the active stage is visible on
an output; every other stage sits as a live thumbnail in a strip on the left
edge. Click a thumbnail (or press a shortcut) to bring that stage on screen.

Tested on **KWin 6.8.4** with Plasma 6.8.4, Qt 6.12 and Wayland (single and
two-output setups, both hiding strategies, nested `kwin_wayland` sessions).

## Features

- One active stage per output and virtual desktop; the rest are hidden.
- Left-edge strip with live stacked `WindowThumbnail`s, app icon and, for
  stages holding more than one window, a `N windows` badge.
- **Similar apps group together**: with *Group windows of the same application*
  enabled, a second Dolphin / Konsole / Firefox window joins the stage that
  already holds a window of that application (instead of taking over the
  screen as a new stage). Hover a grouped tile to split it into one live
  thumbnail per window with its title; click a card to switch to the stage
  with that window focused. Turn the grouping checkbox off to give every
  window its own stage.
- Two hiding strategies: minimize windows (default) or park them on a
  hidden virtual desktop.
- **Minimizing sends the window back to the strip**: minimize the shown window
  (titlebar button, taskbar click, Meta+M) and its stage moves to the strip
  while the next stage takes over (or the desktop stays empty if there is none).
  If its stage still holds other visible windows, only the minimized window
  leaves, as a thumbnail of its own. Restoring it from the taskbar brings its
  stage back.
- Grouping: add the active window to the previous stage, split the active
  window into a stage of its own, or drag a thumbnail onto the shown stage.
  A dropped stage is shown immediately: its windows are restored (even if you
  minimized one by hand) and the dropped window comes to the front focused.
  New windows of an application that is part of a group join that group.
- Optional persistence of groups across sessions.
- Focus integration: Alt+Tab, the taskbar or a notification that focuses a
  hidden window switches to its stage (can be turned off).
- The strip gets out of the way of windows on its column: maximized and
  quick-tiled windows shrink, shift or are left alone (configurable); any other
  window covering the strip makes it slide out to a 2 px handle that peeks back
  on hover. Popups, menus and floating panels slide it away quickly.
- Clicking the desktop sends the active stage to the strip.
- Fixed-size and always-on-top windows (e.g. 1Password Quick Access, a video
  PiP, volume OSDs) float above every stage instead of being hidden.
- Fullscreen windows on the active stage hide the strip; switching stages
  still works.
- GTK/KDE-styled configuration page in *System Settings → Window Management →
  KWin Scripts* and five rebindable global shortcuts.
- Clean unload: disabling the script restores every window it hid.

## Install

Requirements: Plasma 6 (KWin ≥ 6.8 recommended), `kpackagetool6`,
`kwriteconfig6`, `qdbus6`.

From this repository:

```sh
scripts/install.sh            # install or upgrade, then enable in the running session
scripts/install.sh --no-enable  # install only
```

or manually, installing into your user directory:

```sh
# install (use -u to upgrade an installed copy)
kpackagetool6 --type=KWin/Script -i package

# enable (or use System Settings → Window Management → KWin Scripts)
kwriteconfig6 --file kwinrc --group Plugins --key kwin-stage-managerEnabled true
qdbus6 org.kde.KWin /KWin reconfigure
```

Check that KWin loaded it:

```sh
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded kwin-stage-manager
```

**After upgrading, log out and back in.** KWin keeps compiled QML in memory for
the lifetime of the process, so toggling the script off and on keeps running
the old code.

### Disable / uninstall

```sh
scripts/uninstall.sh            # disable, unload and remove the package
scripts/uninstall.sh --purge    # also remove saved group memory (~/.config/kwin-stage-managerrc)
```

Note that disabling restores every window that was hidden. If KWin crashed
instead, minimize-mode windows stay minimized (restore them from the taskbar);
hidden-desktop-mode windows are rescued the next time the script loads.

## Configuration

Settings live behind the gear button next to *Stage Manager* in *System
Settings → Window Management → KWin Scripts*. They are stored in `kwinrc`
under `[Script-kwin-stage-manager]`. **Changes take effect after the script is
restarted** (toggle it off and on, or log out and back in).

| Key | Default | Description |
|---|---|---|
| `StripWidth` | 180 | Strip width in logical pixels (80–600). Also the clearance kept free on the left edge. |
| `MaxVisibleStages` | 6 | Maximum thumbnails shown in a strip (1–20). Stages beyond the cap are still hidden and restored normally; reach them from the taskbar / Alt+Tab (with auto-switch on) or by merging stages. |
| `HidingStrategy` | 0 | `0` = minimize inactive stages; `1` = move them to a virtual desktop named `Stage Manager (hidden)` that is created on demand. |
| `AutoSwitchOnFocus` | true | Switch to a hidden window's stage when it receives focus from Alt+Tab, the taskbar or a notification. |
| `MaximizedPolicy` | 0 | For maximized or quick-tiled windows under the strip: `0` = shrink, `1` = shift right keeping size, `2` = leave alone (the strip slides away). |
| `KeepWindowsClear` | true | When a normal window opens or is maximized over the strip column, move/shrink it to clear the strip. Windows you drag there yourself are left alone; the strip slides away instead. |
| `GroupByClass` | true | Group windows of the same application into one stage: new windows, moved windows and windows from another output/desktop join the stage their app already has (and existing same-app stages are merged). Hover a grouped tile in the strip to split it into its windows. When off, every window gets its own stage. |
| `FloatFixedSizeWindows` | true | Windows that open fixed-size (cannot be resized/maximized) or always-on-top get no stage and float over every stage. |
| `PersistGroups` | false | Save grouped application classes to `~/.config/kwin-stage-managerrc`. |
| `ShowStripOnStart` | true | Show the strip when the script starts; *Toggle Strip* flips it at runtime. |

## Shortcuts

Rebind them in *System Settings → Shortcuts → KWin*, where they appear as
*Stage Manager: …*.

| Default | Action |
|---|---|
| `Meta+Alt+Tab` | Switch to the previous stage on the active output (toggles between the two most recent stages). |
| `Meta+Alt+Shift+Tab` | Cycle through all stages on the active output in creation order. |
| `Meta+Alt+G` | Add the active window to the previous stage (top of the strip) and show that stage. |
| `Meta+Alt+U` | Move the active window into a stage of its own, which is sent to the strip. |
| `Meta+Alt+S` | Show/hide the strip. Hiding it also restores windows that were shrunk or shifted for clearance. |

## Mouse usage

- **Click** a thumbnail to switch to that stage.
- **Drag** a thumbnail out of the strip and drop it over the highlighted area
  to add its windows to the shown stage; they appear at once and the dropped
  window is focused on top. Dropping it back over the strip cancels the drag.
- **Click the desktop** to send the shown stage to the strip (stash it).
- **Minimize a window** to send it back to the strip (see Features). If you
  want a whole window gone from the desktop, minimizing it is enough; restore
  it by clicking its thumbnail or from the taskbar.
- **Click** a window that is visible anyway (with auto-switch turned off, or a
  floating window) to focus it.
- Hover the thin **edge handle** when the strip has slid away for a covering
  window to peek at the thumbnails; they stay while the pointer is over them.

New windows become their own stage and take over the screen, except when they
open minimized (they get a stage but stay in the strip), or when *Group windows
of the same application* is on and their application already has a stage: then
they join that stage and come to the front with it. Dialogs follow their parent
window and are hidden and restored with it.

A stage that holds more than one window (after grouping) draws them as stacked
thumbnails and shows a `2 windows` (or `3 windows`, …) badge in its
bottom-right corner. Up to three windows are stacked while collapsed; the
number in the badge is always the full count. **Hover** a grouped tile and the
stack fans out into one tile per window, each with the window's icon and title;
click one to switch to the stage and focus that window. Moving the pointer away
folds it back. To break a group up again, switch to that stage (so its windows
are on screen), focus the window that should leave the group and press
`Meta+Alt+U` (Split Active Window).

## How it works

The package is a declarative KWin script (`X-Plasma-API: declarativescript`):

```
package/                          the KPackage installed by kpackagetool6
├── metadata.json                 KWin/Script metadata
└── contents/
    ├── config/main.xml           KConfig schema ([Script-kwin-stage-manager] in kwinrc)
    ├── code/stagecore.mjs        all logic + KWin adapter, pure ES module
    └── ui/
        ├── main.qml              entry point: config, shortcuts, one strip per output
        ├── Strip.qml             left-edge strip window for one output
        ├── StageTile.qml         stacked live thumbnails, click / drag-to-merge
        └── config.ui             settings page
tests/
├── fakes.mjs                     fake Workspace / Window / signals
└── run-tests.qml                 unit tests for stagecore.mjs (Qt QML runtime)
tools/nested-session.sh           isolated nested KWin smoke/behaviour test
scripts/install.sh, uninstall.sh  helpers for the user install
```

- **Model** (`stagecore.mjs`): stages have the shape
  `{ id, ctx, members, lastUsed }`, where `members` holds window ids most
  recently used first and `ctx` is `"<output name>|<virtual desktop id>"`.
  Every ctx owns its stages and its active stage. `windowStage` maps window ids
  to stages and `affinity` maps `resourceClass` names to group tokens, which is
  how grouping survives closing all windows of an app (and, with
  `PersistGroups`, a restart).
- **Invariant**: within a ctx only the members (and their transients) of the
  active stage are visible. `switchTo()` shows the target stage first and only
  then hides the others, so the desktop never flashes through.
- **Hiding** goes through a hider (`minimize` or hidden virtual desktop) that
  tracks the windows *it* hid separately from windows you minimized yourself,
  so only its own changes are undone. `shutdown()` (run from
  `Component.onDestruction`) restores everything it hid and leaves windows you
  minimized yourself minimized.
- **Minimize** (`onMinimizedChanged`): in minimize mode a window in the hider's
  set was hidden by the script and ignored. Any other window of the shown stage
  that becomes minimized was minimized by you: it is split off into a
  "detached" stage of its own (parked in the strip, skipped by class-group
  adoption until you pick it), or, if nothing else of that stage is visible,
  the stage itself goes to the strip and the most recent other stage with
  something to show is activated. Restoring a minimized window from outside
  (taskbar, Overview) is treated like focusing it: its stage is switched to.
- The **strip** is a frameless, non-focusable, always-on-top QML `Window` per
  output, excluded from management by its title. It snapshots data from the
  manager imperatively (no bindings to plain JS objects), shows
  `WindowThumbnail`s of the staged windows and polls overlap/fullscreen state
  through manager calls.

## Testing

```sh
# unit tests (429 assertions, pure logic against fake KWin objects)
QT_QPA_PLATFORM=offscreen qml6 tests/run-tests.qml

# nested KWin sessions — isolated config, never touches your session
tools/nested-session.sh --virtual                     # minimize strategy
STRATEGY=desktop tools/nested-session.sh --virtual    # hidden-desktop strategy
OVERLAP=1 tools/nested-session.sh --virtual           # strip slides away / returns
MINIMIZE=1 tools/nested-session.sh --virtual          # minimize -> strip -> restore
MERGE=1 tools/nested-session.sh --virtual             # drag-merge shows the window at once
MERGE=1 STRATEGY=desktop tools/nested-session.sh --virtual
GROUP=1 tools/nested-session.sh --virtual             # similar KWrite windows grouped into one stage
GROUP=1 STRATEGY=desktop tools/nested-session.sh --virtual
OUTPUTS=2 tools/nested-session.sh --virtual           # two outputs
tools/nested-session.sh                               # interactive windowed session

# syntax / schema checks
qmllint package/contents/ui/*.qml
xmllint --noout package/contents/config/main.xml package/contents/ui/config.ui
```

The test cases in `tests/run-tests.qml` cover config parsing, window
classification, startup, switching, shortcuts, new windows, focus auto-switch,
grouping/affinity/persistence, split/merge, stashing, clearance policies, strip
cover, floating windows, transients, removal, virtual desktops, multi-output
contexts, shutdown, hidden-desktop strategy (including stale-window rescue and
cleanup), the minimize-to-strip behaviour (stage hand-over, split-off of a
minimized window from a grouped stage, taskbar restore, sequential minimizes,
auto-switch off, shutdown, floating windows, hidden-desktop strategy), and
drag-merge (a dragged window is shown and focused at once, a hand-minimized
dragged window is restored, and switching away and back keeps both visible),
and similar-app grouping (a second window joins its app's stage, grouping can
be turned off, hover-split exposes all windows and picking one focuses it,
splitting/parking a window keeps new windows out of a hand-minimized stage,
both hiding strategies, and moving a window to another output merges it into
that output's stage of the same app).

The nested harness loads the real script into a throwaway `kwin_wayland`, opens
three KWrite windows (with similar-app grouping turned off unless `GROUP=1`) and runs probes inside KWin to verify that exactly one
stage is visible, that focusing a parked window switches stages, that the strip
has the configured width, that it slides away under a covering window and comes
back, and with `MINIMIZE=1` that minimizing the shown window hands over to the
next stage, that restoring it from the taskbar switches back, and that
minimizing every stage in turn leaves the desktop empty. With `MERGE=1` it
injects a test-only shortcut into a throwaway copy of the package to merge the
top strip tile (the drop action without a pointer) and checks that the dragged
window appears and is focused immediately, both for a plugin-hidden window and
for one the user minimized by hand, and that the merged stage survives switching
away and back. With `GROUP=1` the three KWrite windows are expected to share
one stage and stay visible together while focus moves between them. `--virtual`
fails with a non-zero exit status if a probe fails.

The script logs stage actions to the journal with a `[stage-manager]` prefix
(start/stop, window grouped, stages merged, window split, minimized to strip),
which helps when a tile does something unexpected:

```sh
journalctl --user -f _COMM=kwin_wayland | grep stage-manager
```

## API notes (KWin 6.8)

- Declarative scripts see `Workspace.windows`; `workspace.windowList()` only
  exists in imperative scripts. The adapter uses `Workspace.windows`.
- Declarative scripts use `ShortcutHandler` items (no `registerShortcut`) and
  `KWin.readConfig(key, default)`. There is no config write API, so
  `PersistGroups` uses `QtCore.Settings` in `~/.config/kwin-stage-managerrc`.
- Since KWin 6.8, `import org.kde.kwin` exports an uncreatable `Window` type
  that shadows QtQuick's. `Strip.qml` imports `QtQuick.Window as QW` and
  derives from `QW.Window`.
- `WindowThumbnail` comes from `org.kde.kwin` and takes `client:`. It renders
  minimized windows and windows on other virtual desktops.
- The strip must **not** use `Qt.Tool` (it contains the `Qt.Popup` bit, making
  KWin treat the strip as a focus-grabbing popup). It uses
  `Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus | Qt.BypassWindowManagerHint`
  and the title `STRIP_TITLE` to identify itself.
- KWin ignores `Qt.WindowStaysOnBottomHint` / `keepBelow` for script windows and
  keeps them in the overlay layer, above fullscreen windows. The strip
  therefore hides itself while a fullscreen window is active on its output and
  slides away when a popup-like window or floating panel overlaps it.
- The script config is stored under `[Script-kwin-stage-manager]` in `kwinrc`
  and is only read at start; KWin does not notify scripts of config changes.
- `Component.onDestruction` runs on `unloadScript`, which is why disabling the
  script restores hidden windows. A KWin crash bypasses it; the hidden-desktop
  hider rescues stranded windows on next start (`cleanupStale`).

## Known limitations

- **Fullscreen games and fullscreen video.** The strip hides while a fullscreen
  window is on the shown stage, but switching stages still minimizes or moves
  that window. Wine/Proton games and some XWayland games handle minimization
  badly; use the hidden-desktop strategy for them, or add a *Skip taskbar*
  window rule so they are not managed at all.
- **Apps that misbehave when minimized.** Some apps pause rendering, throttle,
  or restore at the wrong size. Their thumbnails may go stale. Try
  `HidingStrategy=1` if minimizing is a problem.
- **Hidden-desktop tradeoffs.** Parked windows leave the current desktop, so
  the taskbar and default Alt+Tab view no longer list them, and the extra
  desktop is visible in the Pager/Overview. The default minimize strategy keeps
  both working fully.
- **Shrinking maximized windows.** If KWin re-applies maximize geometry because
  the work area changed (panel resized, output reconfigured), the script
  re-checks on later maximize/switch events, not on every work-area change. A
  quick-tiled window is treated like a maximized one and may lose its tile
  state when resized for clearance.
- **Multi-monitor.** Outputs are identified by connector name (e.g. `DP-1`);
  docking stations that rename connectors can split stages. KWin's per-output
  virtual desktops are not handled — the global current desktop is used. When
  an output is unplugged, KWin moves its windows and the stage holding the
  focused window wins.
- **Windows on all desktops** are left alone: they get no stage and are never
  hidden.
- **Floating windows** are classified once when they open (fixed-size or
  keep-above). Turning on “keep above” for an already staged window later does
  not make it float. If you don't want fixed-size app windows to float, turn
  off `FloatFixedSizeWindows`.
- **Transient windows** follow their parent. A dialog without a parent
  (`normalWindow` false, no `transientFor`) is ignored and stays put across
  switches.
- **New windows always take over**, even when they open in the background
  (except grouped or initially minimized ones), matching macOS Stage Manager.
- **Drag-to-merge** works from the strip onto the shown stage. Dragging a real
  window onto a thumbnail is not possible from a KWin script.
- **Stage animations** come from the strip window (slide, fly in/out). Real
  windows use KWin's own minimize animation toward the taskbar; scripts cannot
  point `iconGeometry` at the strip.
- **Desktop click** relies on KWin activating the desktop window. KWin also
  does that when nothing is left to focus (e.g. you minimized the last shown
  window), which stashes the shown stage too.
- **Menus and popups.** The strip sits above normal windows, so it slides away
  while the KDE menu, a context menu, a tooltip, a notification or a floating
  panel overlaps it and returns when that closes. A popup KWin does not report
  as popup-like would be drawn underneath the strip.
- **The edge handle** is 2 px wide and stays above windows while the strip is
  slid away, so it intercepts clicks in that sliver.

## Credits

Inspired by and built with reference to
[`cptn-cosmo/kwin-stage-manager`](https://github.com/cptn-cosmo/kwin-stage-manager)
(MIT), especially its documented KWin 6 scripting pitfalls. This is an
independent implementation with its own core, UI, tests and tooling.

## License

MIT — see [LICENSE](LICENSE).
