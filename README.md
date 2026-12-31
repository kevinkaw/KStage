<p align="center">
  <img src="kstage-icon.svg" alt="KStage logo" width="180">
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
- Maximize/fullscreen overlap the strip; it hides to a 2 px handle and peeks
  back on hover.

### Grouping & dragging
- Same-app windows join one stage (`GroupByClass`).
- Drag a tile/card onto the shown desktop → merge into the active stage.
- Drag a tile/card onto another strip tile → group into that stack.
- Drag a card onto empty strip space → separate into its own tile.
- Shortcuts: add active window to previous stage (`Meta+Alt+G`), split active
  window (`Meta+Alt+U`).
- New windows join the current stage by default (`NewWindowPolicy=1`), so
  opening a file from a file manager stays in the current stack.
- Windows that open minimized get their own strip tile.

### Minimize, restore, focus
- Minimize the shown window → its stage goes to the strip and the next stage
  takes over.
- Minimizing one window of a grouped stage parks it as its own tile;
  sequentially minimized same-app windows share one parked tile.
- Restore from the taskbar → switch back; regroup with its app's stage if one
  is visible.
- Alt+Tab / taskbar / notification focus auto-switches stages
  (`AutoSwitchOnFocus`).
- Click the desktop → stash the shown stage in the strip.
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
| `StripPosition` | 0 | `0` = left edge, `1` = right edge. |
| `TileRotation` | 25 | Tile tilt in degrees (0–60, `0` = flat). |
| `TileShadow` | 0 | Dark matte behind tiles in % (0 = none). |
| `WindowCountStyle` | 0 | Badge: `0` = `3 windows`, `1` = `3`. |
| `NewWindowPolicy` | 1 | `1` = join current stage, `0` = new stage takes over. |
| `MaxVisibleStages` | 6 | Max thumbnails shown in the strip (1–20). |
| `HidingStrategy` | 0 | `0` = minimize inactive stages, `1` = hidden virtual desktop. |
| `AutoSwitchOnFocus` | true | Switch stage when a hidden window gets focus. |
| `MaximizedPolicy` | 2 | `0` = shrink, `1` = shift, `2` = leave alone (slide away/peek). |
| `KeepWindowsClear` | true | Move newly opened normal windows clear of the strip. |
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
- **Hover** a grouped tile → fan out its windows; click a card to focus it.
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
        └── config.ui       settings page
tests/                      fakes + unit tests (Qt QML runtime)
tools/nested-session.sh     isolated nested KWin tests
scripts/install.sh, uninstall.sh
```

## Testing

```sh
# unit tests (560 assertions)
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
