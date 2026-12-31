<p align="center">
  <img src="documentation/logo/KStage-icon.svg" alt="KStage logo" width="180">
</p>

# KStage

A macOS-style Stage Manager for KDE Plasma 6 / KWin 6 on Wayland.

Windows are grouped into **stages**. The active stage stays on screen while the
other stages wait as live thumbnails in a strip on the left or right edge.

Tested on KWin 6.8.4 · Plasma 6.8.4 · Qt 6.12 · Wayland.

## Demo

▶ [Watch the demo video](documentation/video/KStage_DemoVideo2_LowRes.mp4)

## Features

### Windows & groups
1. Minimizing a window sends it to the strip.
2. Clicking on the desktop minimizes all windows in the stage.
3. Drag and drop tiles in the strip to group and ungroup windows.
4. Clicking on a tile / tilegroup switches the stage.
5. Cascade layout by default - Steps newly opened and moved windows diagonally so that every window is easier to reach.

### Tiling
1. Manage your windows using the **Tiling layouts** tile at the top of the strip. Arrange the
  current stage with Grid, Columns, Rows, Main + stack, or your own saved
  layouts.
2. Save, rename, delete and drag-reorder custom layouts; your choices persist
  between sessions.
3. Quickly rearrange windows in tiles with snappable cells.
4. Automatically resize tiled windows using `TileAutoAdjust` (enabled by default).
5. Restore the stage to cascade with each window's original tile using **Untile**.

### The stage & the strip
1. Tiles are live thumbnails.
2. Grouped tiles (stack) show app icons and window-count badge.
3. Hover over the stack to fan out the tiles and click any tile/card to focus that window.
4. Long stacks can be scrolled.
5. New windows are centered with respect to the stage
6. Hover the edge handle to peek the strip when a window covers it.


## Install

```sh
scripts/install.sh             # install/upgrade and enable
scripts/install.sh --no-enable # install only
```

Upgrading an already running script? Log out and back in so KWin reloads the
QML.

Uninstall with `scripts/uninstall.sh` (add `--purge` to remove saved custom
layouts and group memory).

## Settings

Open *System Settings → Window Management → KWin Scripts → KStage* (gear
button). Settings include strip width/position, tile tilt/shadow, tiling gap,
maximized-window behaviour, new-window centring, automatic tile adjustment,
and window grouping.

## Documentation

See [documentation/technical.md](documentation/technical.md) for the full
configuration reference, keyboard shortcuts, mouse controls, architecture,
testing instructions and known limitations. Release history is in
[CHANGELOG.md](CHANGELOG.md).

## Credits

Inspired by and built with reference to
[`cptn-cosmo/kwin-stage-manager`](https://github.com/cptn-cosmo/kwin-stage-manager)
(MIT). Independent implementation with its own core, UI, tests and tooling.

## License

MIT — see [LICENSE](LICENSE).

## Disclaimer

The KStage codebase was developed with the assistance of **DeepSeek V4.1 Flash 1214** using **OpenCode**. The KStage logo was created with **Claude Opus 5.6**.
