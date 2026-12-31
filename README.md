<p align="center">
  <img src="KStage-icon.svg" alt="KStage logo" width="180">
</p>

# KStage

A macOS-style Stage Manager for KDE Plasma 6 / KWin 6 on Wayland.

Windows are split into **stages**. The active stage stays on screen; the other
stages wait as tilted live thumbnails in a strip on the left or right edge.

Tested on KWin 6.8.4 · Plasma 6.8.4 · Qt 6.12 · Wayland.

## Demo

▶ [Watch the demo video](KStage_Demo_LowRes.mp4)

## Features

### Strip
- One active stage per output, virtual desktop and KDE activity.
- Left or right edge (`StripPosition`).
- Tilted live thumbnails (`TileRotation`, default 25° Apple-style).
- macOS-style rounded window corners.
- Optional tile shadow (`TileShadow`, default none).
- One app icon per window in a stack (up to 5) + count badge.
- Count badge label: `3 windows` or compact `3` (`WindowCountStyle`).
- Grouped stacks fan toward the screen center; hover to fan out, click a card
  to focus that window.
- When the stage list grows too long for the output, the stage list becomes
  scrollable (mouse wheel / touchpad anywhere over the strip) with a slim scroll
  indicator. If the **Tiling layouts** tile is shown, it stays fixed at the top.
- The **Tiling layouts** tile only appears while there is at least one
  multi-window stage; otherwise it is hidden and the stage list uses the full
  strip height, centred normally.
- Newly opened windows are centred in the stage area (the work area beside the
  strip, with the strip column reserved even while the strip is hidden), so
  they sit away from the strip and never hide it; wide ones are fitted to that
  area. Disable with `CenterNewWindows=false` to leave new windows at KWin's
  own placement (Cascade mode always places its windows itself). Fullscreen windows overlap the strip, which hides to a 2 px handle and
  peeks back on hover. With `MaximizedPolicy` 0 (shrink) or 1 (shift) maximized
  and quick-tiled windows also reserve the full strip column; the default 2
  leaves them alone and the strip slides away while covered. Existing
  kept-clear windows keep a narrow 15 px edge margin. Tiled stages sit beside
  the strip with a narrow gap to the visible strip edge (default 0 px),
  adjustable with `StageStripGap`.

### Grouping & dragging
- Same-app windows join one stage (`GroupByClass`).
- Drag a tile/card onto the shown desktop → merge into the active stage.
- Drag a tile/card onto another strip tile → group into that stack.
- Drag a card onto empty strip space → separate into its own tile.
- Shortcuts: add active window to previous stage (`Meta+Alt+G`), split active
  window (`Meta+Alt+U`).
- New windows join the current stage by default (`NewWindowPolicy=1`), so
  opening a file from a file manager stays in the current stack. This wins
  over same-app grouping: e.g. Super+E opens Dolphin in the stage on screen
  even if another stage already holds Dolphin windows.
- When no stage is shown (all stages minimized or the desktop stashed), opening
  an app gives it a fresh stage instead of auto-grouping it into a similar
  app's tile in the strip. Windows that open minimized also get their own tile.
- Optional stage layout (`StageLayout`): keep positions or cascade free
  windows (tiling is chosen per stage from the strip panel). Cascade keeps
  window sizes, centres the first window in the work area beside the strip (so
  it is not precisely screen-centred and does not hide the strip), steps newly
  opened or moved windows 64 px diagonally forward in front so each window is
  easy to grab, and leaves the stack alone when switching stages.
- Tiling layouts in Tile mode: a **Tiling layouts** tile at the top of the
  strip opens a panel beside the strip (it never covers the strip) with
  built-in grids (Grid, Columns, Rows, Main + stack) and saved custom layouts.
  Pick a layout to snap the **current stage's** windows into it; other stages
  keep their own arrangement and layout mode. A stage with a single window is
  centred at 75% of the work area rather than stretched to fill it.
  **Untile** reverts the current stage to Cascade and restores each window's
  original (pre-tile) size before re-centring it; **Save current layout** stores
  the stage's present arrangement as a reusable custom layout. Tiled windows
  stay clear of the strip with only a narrow gap to it, including a lone window
  centred at 75% of the remaining work area.
  Custom layouts can be renamed or deleted from the panel, and layout options
  can be reordered by dragging them; the order and selected layout persist in
  `~/.config/kstagerc`.
- Snap windows while tiled: drag a window over the layout and the target cell
  highlights; drop it to snap it there while the displaced window swaps into
  the old cell. Dropping outside the work area leaves the window free.
- Auto-adjust tiled windows (`TileAutoAdjust`, default on): drag the gap
  (gutter) between tiled windows, or resize a tiled window edge, and the
  neighbouring windows adjust automatically so the layout keeps fitting with
  no overlaps. Turn it off to resize tiles individually.

### Minimize, restore, focus
- Minimize the shown window → its stage goes to the strip and the next stage
  takes over.
- Minimizing one window of a grouped stage parks it as its own tile;
  sequentially minimized same-app windows share one parked tile.
- Restore from the taskbar → switch back; regroup with its app's stage if one
  is visible.
- Alt+Tab / taskbar / notification focus auto-switches stages
  (`AutoSwitchOnFocus`).
- Click the desktop → stash the shown stage in the strip. This also works on
  the desktop visible behind the transparent padding of the strip.
- Fixed-size and always-on-top windows float above every stage
  (`FloatFixedSizeWindows`).

### Desktops & outputs
- Stages and strip are per virtual desktop and per KDE activity.
- One strip per output; windows follow when moved between outputs.
- Hiding strategy: minimize (default) or hidden virtual desktop
  (`HidingStrategy=1`).

## Install

From the repository:

```sh
scripts/install.sh             # install/upgrade and enable
scripts/install.sh --no-enable # install only
```

Manually:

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

### Uninstall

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
| `StageLayout` | 0 | Default auto-arrange mode for the shown stage: `0` = keep positions, `1` = cascade, `2` = tile. StageLayout option in Settings offers `0` = keep positions or `1` = cascade; tiling is chosen per stage from the strip's Tiling layouts panel. Cascade preserves each window's size, centres the first window in the work area beside the strip (not on the full screen, so it does not hide the strip), places newly opened or moved windows in the next cascade slot with a 64 px diagonal step (in front), and never resets on stage switches. Tile re-tiles when membership changes; manual moves survive normal switching. Picking a layout or **Untile** in the strip's Tiling layouts panel overrides this per stage and applies only to the current stage; saved custom layouts, their order, and the selected layout persist in `~/.config/kstagerc`. |
| `MaxVisibleStages` | 6 | Max thumbnails shown in the strip (1–20). |
| `HidingStrategy` | 0 | `0` = minimize inactive stages, `1` = hidden virtual desktop. |
| `AutoSwitchOnFocus` | true | Switch stage when a hidden window gets focus. |
| `MaximizedPolicy` | 2 | Maximized/quick-tiled windows: `0` = shrink into the stage area beside the strip, `1` = shift past the strip keeping size, `2` = leave alone (strip slides away/peeks). |
| `TileAutoAdjust` | true | Auto-adjust neighbouring tiled windows when resizing a tiled edge or dragging the gap between tiles; off allows free individual resizing/overlap. |
| `CenterNewWindows` | true | Centre newly opened windows in the stage area beside the strip, reserving the strip column even when the strip is hidden. |
| `KeepWindowsClear` | true | Keep windows clear of the strip: new windows open centred in the area beside the strip (wide ones are fitted or aligned so they do not hide it), tiled stages sit `StageStripGap` away from the visible strip edge, and existing other windows keep a narrow 15 px edge reserve (the strip overlays the rest and slides away). |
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
tests/                      fakes + unit tests (Qt QML runtime)
tools/nested-session.sh     isolated nested KWin tests
scripts/install.sh, uninstall.sh
```

## Testing

```sh
# unit tests (928 assertions)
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

## Credits

Inspired by and built with reference to
[`cptn-cosmo/kwin-stage-manager`](https://github.com/cptn-cosmo/kwin-stage-manager)
(MIT). Independent implementation with its own core, UI, tests and tooling.

## License

MIT — see [LICENSE](LICENSE).

## Disclaimer

The KStage codebase was developed with the assistance of **DeepSeek V4.1 Flash 1214** using **OpenCode**. The KStage logo was created with **Claude Opus 5.6**.
