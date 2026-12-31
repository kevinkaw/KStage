# KStage — Technical Documentation

This document covers configuration, shortcuts, mouse interactions, architecture,
testing and known limitations. For a user-facing overview see the
[README](../README.md).

## Manual installation

```sh
kpackagetool6 --type=KWin/Script -i package
kwriteconfig6 --file kwinrc --group Plugins --key kstageEnabled true
qdbus6 org.kde.KWin /KWin reconfigure
```

Verify it loaded:

```sh
qdbus6 org.kde.KWin /Scripting \
  org.kde.kwin.Scripting.isScriptLoaded kstage
```

> **Upgrading?** Log out and back in. KWin keeps compiled QML in memory for
> the lifetime of the process.

Uninstall:

```sh
scripts/uninstall.sh           # disable, unload and remove
scripts/uninstall.sh --purge   # also remove ~/.config/kstagerc
```

Disabling restores every window KStage hid.

## Configuration

Settings: *System Settings → Window Management → KWin Scripts → KStage* (gear
button). Stored in `kwinrc` under `[Script-kstage]`.

**Restart the script (or log out/in) after changing settings.**

| Key | Default | Description |
|---|---|---|
| `StripWidth` | 180 | Strip width in px (80–600). |
| `StageStripGap` | 0 | Gap in px between tiled windows and the visible strip edge (0–100). |
| `StripPosition` | 0 | `0` = left edge, `1` = right edge. |
| `TileRotation` | 25 | Tile tilt in degrees (0–60, `0` = flat). |
| `TileShadow` | 0 | Dark matte behind tiles in % (0 = none). |
| `WindowCountStyle` | 0 | Badge: `0` = `3 windows`, `1` = `3`. |
| `NewWindowPolicy` | 1 | `1` = join the current stage (takes precedence over same-app grouping), `0` = join the app's existing stage or open as a new stage. |
| `StageLayout` | 1 | Default auto-arrange mode: `0` = keep positions, `1` = cascade. Settings offers these two; tiling is chosen per stage from the strip panel. Cascade preserves window sizes, centres the first window beside the strip, steps newly opened or moved windows 64 px diagonally in front, and never resets on stage switches. Tile re-tiles when membership changes; manual moves survive normal switching. Picking a layout or **Untile** overrides this per stage and applies only to the current stage; saved custom layouts, their order, and the selected layout persist in `~/.config/kstagerc`. |
| `MaxVisibleStages` | 6 | Max thumbnails shown in the strip (1–20). |
| `HidingStrategy` | 0 | `0` = minimize inactive stages, `1` = hidden virtual desktop. |
| `AutoSwitchOnFocus` | true | Switch stage when a hidden window gets focus. |
| `MaximizedPolicy` | 2 | Maximized/quick-tiled windows: `0` = shrink into the stage area beside the strip, `1` = shift past the strip keeping size, `2` = leave alone (strip slides away/peeks). |
| `TileAutoAdjust` | true | Auto-adjust neighbouring tiled windows when resizing a tiled edge or dragging the gap between tiles; off allows free individual resizing/overlap. |
| `CenterNewWindows` | true | Centre newly opened windows in the stage area beside the strip, reserving the strip column even when the strip is hidden. |
| `KeepWindowsClear` | true | Keep windows clear of the strip: new windows open centred in the area beside the strip (wide ones are fitted or aligned so they do not hide it), tiled stages sit `StageStripGap` away from the visible strip edge, and existing other windows keep a narrow 15 px edge reserve. |
| `GroupByClass` | true | Group windows of the same application. |
| `FloatFixedSizeWindows` | true | Float fixed-size / always-on-top windows above stages. |
| `PersistGroups` | false | Save grouped app classes to `~/.config/kstagerc`. |
| `ShowStripOnStart` | true | Show the strip on start. |

## Shortcuts

Rebind in *System Settings → Shortcuts → KWin* (listed as *KStage: …*).

| Default | Action |
|---|---|
| `Meta+Alt+Tab` | Previous stage on active output |
| `Meta+Alt+Shift+Tab` | Cycle all stages in creation order |
| `Meta+Alt+G` | Add active window to previous stage and show it |
| `Meta+Alt+U` | Split active window into its own stage |
| `Meta+Alt+S` | Show/hide the strip |

## Mouse usage

- **Click** a strip tile → switch to that stage.
- **Wheel** anywhere over a long strip → scroll the stage list, whether or not
  a grouped tile is fanned out; the layouts tile, when shown, stays fixed at the
  top.
- **Hover** a grouped tile → fan out its windows; click a card to focus it.
- **Hover** the **Tiling layouts** tile at the top of the strip → open the
  tiling layout panel beside the strip. Click a layout to tile the current
  stage, drag a layout row to reorder it, click **Untile** to revert the
  current stage to Cascade, or **Save current layout** to keep its current
  arrangement. Saved custom layouts show rename (✎) and delete (✕) buttons in
  the panel.
- **Drag** a window in Tile mode near a grid cell → the cell highlights; drop
  to snap the window into that cell (the window already there swaps cells).
- **Drag the gap** between tiled windows, or resize a tiled window edge → the
  neighbouring tiles adjust to fit (with `TileAutoAdjust` enabled).
- **Drag** a tile/card:
  - onto the shown desktop → merge into the active stage
  - onto another strip tile → group into that stack
  - onto empty strip space → separate into its own tile
  - back onto itself → cancel
- **Drag** a window out of a stack: hover the tile, drag the card you want.
- **Minimize** a window → send it back to the strip.
- **Click the desktop** → stash the shown stage.
- **Hover the edge handle** when the strip is hidden → peek at thumbnails.

Dialogs follow their parent window. Windows on all desktops or all activities
are left alone.

## How it works

- `stagecore.mjs`: state machine + KWin adapter, no QML imports.
  - A stage is `{ id, ctx, members, lastUsed }`.
  - `ctx` = output + virtual desktop (+ activity when KWin reports one).
  - `windowStage` maps window ids to stages; `affinity` remembers grouped app
    classes.
  - Invariant: only members (and transients) of the active stage are visible.
  - Hiders track windows KStage hid separately from windows you minimized.
  - `shutdown()` restores everything KStage hid.
- `Strip.qml` / `StageTile.qml`: one frameless overlay strip window per output.
  - Snapshot data from the manager; show live `WindowThumbnail`s.
  - Tiles cover-crop thumbnails to a uniform card size with rounded corners.
  - Strip slides away when covered and peeks at the 2 px edge handle.
- `TileGutter.qml`: small transparent drag handles over the gaps between tiled
  windows for resizing neighbouring tiles.

```
package/                    KPackage installed by kpackagetool6
├── metadata.json
└── contents/
    ├── config/main.xml     KConfig schema ([Script-kstage])
    ├── code/stagecore.mjs  logic + KWin adapter
    └── ui/
        ├── main.qml        entry point: config, shortcuts, strips
        ├── Strip.qml       edge strip window for one output
        ├── StageTile.qml   stacked live thumbnails, drag/click
        ├── TilingLayoutsTile.qml  fixed top tile opening the layout panel
        ├── TilingPanel.qml        layout options, reorder, rename/delete, Untile, save
        ├── LayoutNameDialog.qml   focusable rename dialog for custom layouts
        ├── TileGutter.qml         draggable gap handles between tiled windows
        └── config.ui       settings page
documentation/              logo, demo video, technical docs
tests/                      fakes + unit tests (Qt QML runtime)
tools/nested-session.sh     isolated nested KWin tests
scripts/install.sh, uninstall.sh
```

## Testing

```sh
# unit tests (938 assertions)
QT_QPA_PLATFORM=offscreen qml6 tests/run-tests.qml

# nested KWin suites (isolated, never touches your session)
tools/nested-session.sh --virtual
MINIMIZE=1 tools/nested-session.sh --virtual
MERGE=1 tools/nested-session.sh --virtual
GROUP=1 tools/nested-session.sh --virtual
OVERLAP=1 tools/nested-session.sh --virtual
OUTPUTS=2 tools/nested-session.sh --virtual
STRIP_POSITION=1 tools/nested-session.sh --virtual

# static checks
make check
```

## Logs

Actions are logged to the journal with a `[kstage]` prefix:

```sh
journalctl --user -f _COMM=kwin_wayland | grep kstage
```

## Known limitations

- **Fullscreen games**: use `HidingStrategy=1` or a *Skip taskbar* window rule.
- **Minimized apps**: some throttle or restore at wrong sizes; try
  `HidingStrategy=1`.
- **Hidden desktop**: parked windows leave the current desktop, so the taskbar
  and default Alt+Tab don't list them; the hidden desktop shows in Pager.
- **Maximized windows**: KWin may re-apply maximize geometry on work-area
  changes; quick-tiled windows may lose tile state when resized for clearance.
- **Multi-monitor**: outputs use connector names; docking stations that rename
  connectors can split stages. KWin's per-output virtual desktops are not
  handled.
- **All-desktop / all-activity windows** are left alone: no stage, never hidden.
- **Floating windows** are classified once on open; fixed-size or keep-above
  windows float, and turning on keep-above later doesn't make them float.
- **Drag-to-merge** is from the strip onto the shown stage or another tile, one
  window at a time. Dragging a real desktop window onto a thumbnail isn't
  possible from a KWin script.
- **Menus/popups**: the strip sits above normal windows, so it slides away
  while menus, tooltips, notifications or floating panels overlap it.
- **Edge handle**: 2 px wide and stays above windows when slid away.
