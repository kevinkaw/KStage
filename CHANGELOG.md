# Changelog

## v1.4.0

### New features

**Tiling**
+ Layouts panel with built-in Grid, Columns, Rows and Main + stack layouts
+ Custom layouts: save, rename, delete and reorder by dragging; persisted in `~/.config/kstagerc`
+ Untile action reverts the current stage to Cascade and restores original window sizes
+ Snap windows to cells by dragging; displaced window swaps into the old cell
+ Auto-adjust tiled windows when resizing an edge or dragging the gap between tiles
+ `TileAutoAdjust` setting to enable or disable automatic adjustment
+ `StageStripGap` setting for the gap between tiled windows and the strip (default 0 px)
+ Single tiled window centred at 75% of the remaining work area

**Strip**
+ Scrollable stage list with mouse wheel / touchpad
+ Slim scroll indicator; Tiling layouts tile stays fixed at the top
+ Scroll indicator placed a quarter of the original distance from the tiles

**Window management**
+ `CenterNewWindows` setting to centre new windows in the stage area beside the strip
+ New windows reserve the strip column even when hidden; wide/maximized windows are fitted or aligned
+ `StageLayout` setting with Keep positions and Cascade modes
+ Cascade centres its start in the stage area and steps new/moved windows 64 px diagonally
+ Per-stage tiling chosen from the strip panel, independent of global `StageLayout`
+ Minimized new windows and windows opened with no active stage get their own tile

**Settings and security**
+ Spinbox and checkbox controls for the new options
+ Plain-text rendering for window titles and custom layout names to prevent rich-text injection

### Changed

**Window behaviour**
• `NewWindowPolicy=1` prefers joining the current stage over same-app grouping
• `MaximizedPolicy` Shrink/Shift now reserve the full strip column; default remains Leave alone

**Tiling and strip UI**
• Tiled windows sit close to the visible strip edge with a narrow configurable gap
• Tiled strip spacing restored to the original tile gap and expanded-stack gap

**Testing**
• Test coverage increased from 560 to 938 assertions

### Fixed
• Newly opened windows are no longer moved back over the strip by KWin's late placement or maximize
• Cascade still steps newly opened windows correctly alongside `CenterNewWindows`
• Main + stack gutter drags resize the main window and the stack evenly instead of doubling one side
• Wide and maximized new windows no longer hide the strip
• Custom tiling layout cells are validated and clamped when loaded

### Removed
- Tile option from the `StageLayout` settings dropdown; tiling is selected per stage from the strip panel
