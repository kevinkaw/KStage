// SPDX-License-Identifier: MIT
//
// KStage — macOS-style Stage Manager for KDE Plasma 6 / KWin 6 (Wayland) — core logic.
//
// This module has no QML imports and never references KWin globals directly.
// Everything KWin-specific goes through a `platform` adapter (see
// createKWinPlatform at the bottom), which lets the whole state machine be
// tested under a plain JS engine with fake windows (tests/run-tests.qml).
//
// Runs inside QML's V4 engine, so keep to ES2017: no class fields, no private
// members, no top-level await.

export const VERSION = "1.4.0";
export const Strategy = Object.freeze({ Minimize: "minimize", HiddenDesktop: "desktop" });
export const ClearancePolicy = Object.freeze({ Shrink: 0, Offset: 1, Off: 2 });
export const StageLayout = Object.freeze({ Keep: 0, Cascade: 1, Tile: 2 });

// Internal QML windows created by scripts are reported as normal windows with
// an empty resourceClass, so the title is the only reliable way to spot ours.
export const STRIP_TITLE = "KStage Strip";
export const GUTTER_TITLE = "KStage Gutter";
export const HIDDEN_DESKTOP_NAME = "KStage (hidden)";

// KWin::MaximizeMode bit: MaximizeHorizontal. Together with MaximizeVertical it
// forms MaximizeFull (3), which is what `maximizeMode` reads.
const MAXIMIZE_HORIZONTAL = 2;

// Stage layout geometry. Cascade offsets each newly placed window from the
// centre of the work area; tiles get a small gap so adjacent windows stay
// distinct.
const CASCADE_STEP = 64;
const TILE_GAP = 12;
// Smallest width/height a tiled window can be shrunk to by auto-adjusting or
// dragging a gutter between tiles.
const TILE_MIN_SIZE = 60;
// Windows only keep a narrow 15 px reserve at the screen edge; the strip
// itself overlays them and slides away to its edge handle while covered.
const STRIP_WORKAREA_RESERVE = 15;
// A lone window in a tiled stage is centred at this fraction of the work area
// instead of being stretched to almost fill it.
const SINGLE_TILE_FRACTION = 0.75;
// Transparent side padding inside the strip window (shared with Strip.qml).
export const STRIP_PADDING = 14;

export function defaultConfig() {
    return {
        stripWidth: 180,
        // Gap between tiled windows and the visible edge of the strip.
        stageStripGap: 0,
        maxStages: 6,
        strategy: Strategy.Minimize,
        autoSwitch: true,
        // Default: maximized/tiled windows take the full screen and overlap
        // the strip, which then slides away and peeks back on hover.
        clearancePolicy: ClearancePolicy.Off,
        keepClear: true,
        // When resizing/dragging a tiled window edge or the gutter between
        // tiles, adjust the neighbouring windows so they keep fitting without
        // overlapping.
        tileAutoAdjust: true,
        // Centre newly opened windows in the stage area beside the strip.
        centerNewWindows: true,
        groupByClass: true,
        floatFixedSize: true,
        persistGroups: false,
        stripVisible: true,
        stripOnRight: false,
        // Apple-style tilt of the strip tiles in degrees (0 = flat).
        tileRotation: 25,
        // Dark matte/shadow strength behind the tiles (0 = none, 100 = solid).
        tileShadow: 0,
        // Window count badge: false = "3 windows", true = "3".
        compactCountLabel: false,
        // New windows: 0 = open as a stage of their own (take over the screen),
        // 1 = join the currently shown stage (e.g. opening a file from a file
        // manager keeps it in the current stack).
        newWindowPolicy: 1,
        // How a stage's free windows are arranged when it is first shown or
        // changes membership: 0 = keep their positions, 1 = cascade, 2 = tile.
        stageLayout: StageLayout.Cascade,
    };
}

// KWin.readConfig() hands back QVariants whose JS type depends on how the value
// was stored (a bool written by the settings dialog may arrive as "true").
export function normalizeConfig(raw) {
    raw = raw || {};
    const d = defaultConfig();
    const toInt = (v, def) => {
        const n = parseInt(v, 10);
        return isNaN(n) ? def : n;
    };
    const toBool = (v, def) => {
        if (v === undefined || v === null || v === "") return def;
        if (typeof v === "string") return v.toLowerCase() === "true";
        return !!v;
    };
    const rawGap = raw.StageStripGap !== undefined ? raw.StageStripGap
        : raw.StageGap !== undefined ? raw.StageGap
        : raw.TileStripGap !== undefined ? raw.TileStripGap
        : raw.StripGap;
    const rawAutoAdjust = raw.TileAutoAdjust !== undefined ? raw.TileAutoAdjust
        : raw.AutoAdjustTiled !== undefined ? raw.AutoAdjustTiled
        : raw.AutoAdjustTiledWindows !== undefined ? raw.AutoAdjustTiledWindows
        : raw.TilingAutoAdjust;
    return {
        stripWidth: Math.max(80, toInt(raw.StripWidth, d.stripWidth)),
        stageStripGap: Math.min(100, Math.max(0, toInt(rawGap, d.stageStripGap))),
        maxStages: Math.max(1, toInt(raw.MaxVisibleStages, d.maxStages)),
        strategy: toInt(raw.HidingStrategy, 0) === 1 ? Strategy.HiddenDesktop : Strategy.Minimize,
        autoSwitch: toBool(raw.AutoSwitchOnFocus, d.autoSwitch),
        clearancePolicy: Math.min(2, Math.max(0, toInt(raw.MaximizedPolicy, d.clearancePolicy))),
        keepClear: toBool(raw.KeepWindowsClear, d.keepClear),
        tileAutoAdjust: toBool(rawAutoAdjust, d.tileAutoAdjust),
        centerNewWindows: toBool(raw.CenterNewWindows, d.centerNewWindows),
        groupByClass: toBool(raw.GroupByClass, d.groupByClass),
        floatFixedSize: toBool(raw.FloatFixedSizeWindows, d.floatFixedSize),
        persistGroups: toBool(raw.PersistGroups, d.persistGroups),
        stripVisible: toBool(raw.ShowStripOnStart, d.stripVisible),
        stripOnRight: toInt(raw.StripPosition, 0) === 1,
        tileRotation: Math.min(60, Math.max(0, toInt(raw.TileRotation, d.tileRotation))),
        tileShadow: Math.min(100, Math.max(0, toInt(raw.TileShadow, d.tileShadow))),
        compactCountLabel: toInt(raw.WindowCountStyle, 0) === 1,
        newWindowPolicy: toInt(raw.NewWindowPolicy, d.newWindowPolicy) === 0 ? 0 : 1,
        stageLayout: Math.min(StageLayout.Tile, Math.max(StageLayout.Keep, toInt(raw.StageLayout, d.stageLayout))),
    };
}

// Geometry for the tile layout. `area` is the usable work area with
// x/y/width/height. Returns one rectangle per window in window order.
export function tileRects(count, area) {
    const out = [];
    if (count <= 0) return out;
    const cols = Math.ceil(Math.sqrt(count));
    const rows = Math.ceil(count / cols);
    const width = Math.max(1, Math.floor((area.width - TILE_GAP * (cols + 1)) / cols));
    const height = Math.max(1, Math.floor((area.height - TILE_GAP * (rows + 1)) / rows));
    for (let i = 0; i < count; i++) {
        const col = i % cols;
        const row = Math.floor(i / cols);
        out.push({
            x: area.x + TILE_GAP + col * (width + TILE_GAP),
            y: area.y + TILE_GAP + row * (height + TILE_GAP),
            width: width,
            height: height,
        });
    }
    return out;
}

// Named tiling presets shown in the strip's "Tiling layouts" panel.
// "grid" keeps the original near-square auto grid; the others shape the same
// windows into columns, rows or a large main window with a side stack.
export function defaultTilingLayouts() {
    return [
        { id: "grid", name: "Grid", kind: "grid" },
        { id: "columns", name: "Columns", kind: "columns" },
        { id: "rows", name: "Rows", kind: "rows" },
        { id: "main-left", name: "Main + stack", kind: "main-left" },
    ];
}

export function normalizeTilingLayouts(raw) {
    const defaults = defaultTilingLayouts();
    if (!Array.isArray(raw) || !raw.length) return defaults;
    const out = [];
    const seen = new Set();
    for (const item of raw) {
        if (!item || typeof item !== "object") continue;
        const id = String(item.id || "");
        if (!id || seen.has(id)) continue;
        let kind = String(item.kind || "");
        if (kind !== "grid" && kind !== "columns" && kind !== "rows" &&
            kind !== "main-left" && kind !== "custom") kind = "grid";
        let cells;
        if (kind === "custom") {
            if (!Array.isArray(item.cells) || !item.cells.length) continue;
            cells = [];
            let bad = false;
            for (const c of item.cells) {
                const x = Number(c && c.x), y = Number(c && c.y);
                const w = Number(c && c.w), h = Number(c && c.h);
                if (!isFinite(x) || !isFinite(y) || !isFinite(w) || !isFinite(h) || w <= 0 || h <= 0) {
                    bad = true;
                    break;
                }
                cells.push({
                    x: Math.max(0, Math.min(1, x)),
                    y: Math.max(0, Math.min(1, y)),
                    w: Math.max(0.001, Math.min(1, w)),
                    h: Math.max(0.001, Math.min(1, h)),
                });
            }
            if (bad) continue;
        }
        const name = String(item.name || (kind === "custom" ? "Custom" : id));
        out.push(kind === "custom" ? { id: id, name: name, kind: kind, cells: cells } : { id: id, name: name, kind: kind });
        seen.add(id);
    }
    // Built-ins survive an older/partial saved state.
    for (const d of defaults) {
        if (!seen.has(d.id)) out.push(d);
    }
    return out;
}

function customCellRect(cell, area) {
    return {
        x: area.x + Math.round(cell.x * area.width),
        y: area.y + Math.round(cell.y * area.height),
        width: Math.max(1, Math.round(cell.w * area.width)),
        height: Math.max(1, Math.round(cell.h * area.height)),
    };
}

// Vertical layout of the strip's stage list. The fixed Tiling layouts tile is
// always shown above the list; when the stages no longer fit in the viewport,
// the list starts at the top and becomes scrollable instead of overflowing.
export function stripListMetrics(stageCount, height, tileHeight, gap, pad, showTilingTile) {
    const stages = Math.max(0, stageCount);
    const withTile = showTilingTile === undefined ? true : !!showTilingTile;
    const stageContentHeight = stages
        ? stages * tileHeight + (stages - 1) * gap
        : 0;
    let tileY;
    let listY;
    if (withTile) {
        const count = stages + 1; // fixed Tiling layouts tile + stages
        const total = count * tileHeight + Math.max(0, count - 1) * gap;
        tileY = Math.max(pad, Math.round((height - total) / 2));
        listY = tileY + tileHeight + gap;
    } else {
        // No multi-window stage: the Tiling layouts tile is hidden and the
        // stage list takes the whole strip height and centres normally.
        tileY = pad;
        listY = Math.max(pad, Math.round((height - stageContentHeight) / 2));
    }
    const listHeight = Math.max(0, height - pad - listY);
    return {
        tileVisible: withTile,
        tileY: tileY,
        listY: listY,
        listHeight: listHeight,
        stageContentHeight: stageContentHeight,
        scrollable: stageContentHeight > listHeight + 0.5,
    };
}

export function singleTileRect(area) {
    const width = Math.max(1, Math.round(area.width * SINGLE_TILE_FRACTION));
    const height = Math.max(1, Math.round(area.height * SINGLE_TILE_FRACTION));
    return {
        x: area.x + Math.round((area.width - width) / 2),
        y: area.y + Math.round((area.height - height) / 2),
        width: width,
        height: height,
    };
}

// Rectangles for one tiling layout with `count` windows in `area`.
// `flushSide` ("left" or "right") drops the outer gap on the side next to the
// strip so tiled windows sit only a narrow gap away from it; the strip column
// itself is still reserved by `area`.
export function tilingLayoutRects(layout, count, area, flushSide) {
    if (count <= 0) return [];
    const l = layout || { kind: "grid" };
    // A single window is always centred at 75% rather than stretched or tied
    // to a cell, so it is never left off-centre or effectively maximized.
    if (count === 1) return [singleTileRect(area)];
    const flushLeft = flushSide === "left";
    const flushRight = flushSide === "right";
    const gapLeft = flushLeft ? 0 : TILE_GAP;
    const gapRight = flushRight ? 0 : TILE_GAP;
    if (l.kind === "columns") {
        const out = [];
        const w = Math.max(1, Math.floor((area.width - gapLeft - gapRight - TILE_GAP * (count - 1)) / count));
        const h = Math.max(1, area.height - 2 * TILE_GAP);
        for (let i = 0; i < count; i++) {
            out.push({
                x: area.x + gapLeft + i * (w + TILE_GAP),
                y: area.y + TILE_GAP,
                width: w,
                height: h,
            });
        }
        return out;
    }
    if (l.kind === "rows") {
        const out = [];
        const w = Math.max(1, area.width - gapLeft - gapRight);
        const h = Math.max(1, Math.floor((area.height - TILE_GAP * (count + 1)) / count));
        for (let i = 0; i < count; i++) {
            out.push({
                x: area.x + gapLeft,
                y: area.y + TILE_GAP + i * (h + TILE_GAP),
                width: w,
                height: h,
            });
        }
        return out;
    }
    if (l.kind === "main-left") {
        const usable = {
            x: area.x + gapLeft,
            y: area.y + TILE_GAP,
            width: Math.max(1, area.width - gapLeft - gapRight),
            height: Math.max(1, area.height - 2 * TILE_GAP),
        };
        const mainW = Math.max(1, Math.floor((usable.width - TILE_GAP) * 0.62));
        const sideW = Math.max(1, usable.width - mainW - TILE_GAP);
        const out = [{ x: usable.x, y: usable.y, width: mainW, height: usable.height }];
        const k = count - 1;
        const sideH = Math.max(1, Math.floor((usable.height - TILE_GAP * (k - 1)) / k));
        for (let i = 0; i < k; i++) {
            out.push({
                x: usable.x + mainW + TILE_GAP,
                y: usable.y + i * (sideH + TILE_GAP),
                width: sideW,
                height: sideH,
            });
        }
        return out;
    }
    if (l.kind === "custom" && Array.isArray(l.cells) && l.cells.length >= count) {
        const out = [];
        for (let i = 0; i < count; i++) out.push(customCellRect(l.cells[i], area));
        return out;
    }
    const cols = Math.ceil(Math.sqrt(count));
    const rows = Math.ceil(count / cols);
    const width = Math.max(1, Math.floor((area.width - gapLeft - gapRight - TILE_GAP * (cols - 1)) / cols));
    const height = Math.max(1, Math.floor((area.height - TILE_GAP * (rows + 1)) / rows));
    const out = [];
    for (let i = 0; i < count; i++) {
        const col = i % cols;
        const row = Math.floor(i / cols);
        out.push({
            x: area.x + gapLeft + col * (width + TILE_GAP),
            y: area.y + TILE_GAP + row * (height + TILE_GAP),
            width: width,
            height: height,
        });
    }
    return out;
}

// Normalised 0..1 rectangles for a small preview card in the panel.
export function tilingLayoutPreviewRects(layout) {
    const W = 120, H = 80;
    const area = { x: 0, y: 0, width: W, height: H };
    const l = layout || { kind: "grid" };
    let rects;
    if (l.kind === "custom" && Array.isArray(l.cells)) {
        rects = l.cells.map(c => ({ x: c.x * W, y: c.y * H, width: c.w * W, height: c.h * H }));
    } else if (l.kind === "grid") {
        rects = tilingLayoutRects(l, 4, area);
    } else if (l.kind === "columns" || l.kind === "rows") {
        rects = tilingLayoutRects(l, 3, area);
    } else {
        rects = tilingLayoutRects(l, 3, area);
    }
    return rects.map(r => ({
        x: r.x / W, y: r.y / H, width: r.width / W, height: r.height / H,
    }));
}

// Gutters (draggable gaps) between adjacent tiled rectangles. Returns one
// entry per continuous vertical/horizontal boundary, with pairs of rect
// indices on either side. Used by the tiling auto-adjust gutter overlay.
export function tilingGuttersFromRects(rects) {
    const vertical = new Map();
    const horizontal = new Map();
    if (!Array.isArray(rects) || rects.length < 2) return [];
    const maxGap = TILE_GAP + 4;
    for (let i = 0; i < rects.length; i++) {
        const a = rects[i];
        for (let j = i + 1; j < rects.length; j++) {
            const b = rects[j];
            const vTop = Math.max(a.y, b.y);
            const vBottom = Math.min(a.y + a.height, b.y + b.height);
            if (vBottom - vTop > 0.5) {
                let l = null, r = null;
                if (a.x + a.width <= b.x + 0.5 && b.x - (a.x + a.width) <= maxGap) { l = i; r = j; }
                else if (b.x + b.width <= a.x + 0.5 && a.x - (b.x + b.width) <= maxGap) { l = j; r = i; }
                if (l !== null) {
                    const L = rects[l], R = rects[r];
                    const leftEdge = L.x + L.width;
                    const key = Math.round((leftEdge + R.x) / 2);
                    let g = vertical.get(key);
                    if (!g) {
                        g = {
                            id: "v:" + key, orientation: "vertical", boundary: key,
                            pairs: [], gapX: leftEdge, gapW: Math.max(0, R.x - leftEdge),
                            top: vTop, bottom: vBottom,
                        };
                        vertical.set(key, g);
                    }
                    g.pairs.push({ a: l, b: r });
                    g.gapX = Math.min(g.gapX, leftEdge);
                    g.gapW = Math.max(g.gapW, R.x - leftEdge);
                    g.top = Math.min(g.top, vTop);
                    g.bottom = Math.max(g.bottom, vBottom);
                }
            }
            const hLeft = Math.max(a.x, b.x);
            const hRight = Math.min(a.x + a.width, b.x + b.width);
            if (hRight - hLeft > 0.5) {
                let t = null, btm = null;
                if (a.y + a.height <= b.y + 0.5 && b.y - (a.y + a.height) <= maxGap) { t = i; btm = j; }
                else if (b.y + b.height <= a.y + 0.5 && a.y - (b.y + b.height) <= maxGap) { t = j; btm = i; }
                if (t !== null) {
                    const T = rects[t], B = rects[btm];
                    const topEdge = T.y + T.height;
                    const key = Math.round((topEdge + B.y) / 2);
                    let g = horizontal.get(key);
                    if (!g) {
                        g = {
                            id: "h:" + key, orientation: "horizontal", boundary: key,
                            pairs: [], gapY: topEdge, gapH: Math.max(0, B.y - topEdge),
                            left: hLeft, right: hRight,
                        };
                        horizontal.set(key, g);
                    }
                    g.pairs.push({ a: t, b: btm });
                    g.gapY = Math.min(g.gapY, topEdge);
                    g.gapH = Math.max(g.gapH, B.y - topEdge);
                    g.left = Math.min(g.left, hLeft);
                    g.right = Math.max(g.right, hRight);
                }
            }
        }
    }
    const out = [];
    for (const g of vertical.values()) {
        out.push({
            id: g.id, orientation: g.orientation, boundary: g.boundary, pairs: g.pairs,
            rect: { x: g.gapX, y: g.top, width: Math.max(1, g.gapW), height: Math.max(1, g.bottom - g.top) },
        });
    }
    for (const g of horizontal.values()) {
        out.push({
            id: g.id, orientation: g.orientation, boundary: g.boundary, pairs: g.pairs,
            rect: { x: g.left, y: g.gapY, width: Math.max(1, g.right - g.left), height: Math.max(1, g.gapH) },
        });
    }
    return out;
}

// "manage"    — a top-level application window; gets a stage.
// "transient" — dialog/child with a parent; follows its parent's stage.
// "ignore"    — panels, notifications, OSDs, popups, skip-taskbar windows, ours.
export function classify(w, platform) {
    if (!w || w.deleted) return "ignore";
    if (platform && platform.isOwnWindow(w)) return "ignore";
    if (w.transient && w.transientFor) return "transient";
    if (!w.normalWindow || w.specialWindow || w.skipTaskbar) return "ignore";
    // `managed` is false for override-redirect / unmanaged X11 windows.
    if (w.managed === false) return "ignore";
    return "manage";
}

// Windows that must be allowed to draw above the strip: the application
// launcher, context menus, tooltips, notifications, OSDs. KWin keeps internal
// windows created by scripts in its overlay layer no matter what flags or
// keepBelow say, so the strip slides out of their way instead.
export function isPopupLike(w, platform) {
    if (!w || w.deleted || w.desktopWindow) return false;
    if (platform && platform.isOwnWindow(w)) return false;
    return !!(w.appletPopup || w.popupWindow || w.dropdownMenu || w.popupMenu || w.tooltip ||
        w.comboBox || w.notification || w.criticalNotification || w.onScreenDisplay);
}

// Fixed-size (can't be resized or maximized) or always-on-top helpers (e.g.
// launcher popups, picture-in-picture) get no stage and float over every stage.
export function isFloating(w) {
    return (!w.resizeable && !w.maximizable) || !!w.keepAbove;
}

// Topmost ancestor through transientFor links.
export function rootOf(w) {
    let r = w;
    for (let i = 0; i < 16 && r && r.transient && r.transientFor; i++) r = r.transientFor;
    return r;
}

// ---------------------------------------------------------------------------
// Hiding strategies. A "group" is [root, ...transients]. Everything that hides
// or shows windows goes through the object returned here.
// ---------------------------------------------------------------------------
export function createHider(kind, platform) {
    if (kind === Strategy.HiddenDesktop) return createDesktopHider(platform);
    return createMinimizeHider(platform);
}

function createMinimizeHider(platform) {
    const hidden = new Set();
    return {
        kind: Strategy.Minimize,
        isHidden(w) {
            return hidden.has(platform.id(w));
        },
        hide(group) {
            // Parent first: KWin minimizes transients along with their main
            // window, so they are usually already minimized by the time we get
            // to them. Restoring the parent brings them back.
            for (const w of group) {
                if (w.minimized) continue;
                hidden.add(platform.id(w));
                w.minimized = true;
            }
        },
        show(group) {
            for (const w of group) {
                if (!hidden.delete(platform.id(w))) continue;
                w.minimized = false;
            }
        },
        forget(w) {
            hidden.delete(platform.id(w));
        },
        originalDesktopId() {
            return undefined;
        },
        restoreAll(windows) {
            for (const w of windows) this.show([w]);
            hidden.clear();
        },
        cleanupStale() {},
    };
}

function createDesktopHider(platform) {
    const saved = new Map(); // window id -> VirtualDesktop[] it lived on
    return {
        kind: Strategy.HiddenDesktop,
        isHidden(w) {
            return saved.has(platform.id(w));
        },
        hide(group) {
            // Target lookup first so we never record the hidden desktop itself.
            const target = platform.ensureHiddenDesktop();
            if (!target) return;
            // Children first: if KWin syncs a transient's desktops to its
            // parent, we would otherwise record the hidden desktop as original.
            for (let i = group.length - 1; i >= 0; i--) {
                const w = group[i];
                const id = platform.id(w);
                if (saved.has(id)) continue;
                const desks = platform.desktopsOf(w);
                if (desks.length === 1 && desks[0] === target) continue;
                saved.set(id, desks);
                w.desktops = [target];
            }
        },
        show(group) {
            for (const w of group) {
                const id = platform.id(w);
                const desks = saved.get(id);
                if (!desks) continue;
                saved.delete(id);
                w.desktops = desks.length ? desks : [platform.currentDesktop()];
            }
        },
        forget(w) {
            saved.delete(platform.id(w));
        },
        originalDesktopId(w) {
            const desks = saved.get(platform.id(w));
            if (!desks) return undefined;
            return desks.length === 1 ? desks[0].id : null;
        },
        restoreAll(windows) {
            for (const w of windows) this.show([w]);
            saved.clear();
            platform.removeHiddenDesktop();
        },
        // A previous run that crashed or was killed can leave windows parked on
        // the hidden desktop. Bring them back before we start.
        cleanupStale() {
            const hiddenDesk = platform.findHiddenDesktop();
            if (!hiddenDesk) return;
            for (const w of platform.windows()) {
                const desks = platform.desktopsOf(w);
                if (desks.length === 1 && desks[0] === hiddenDesk) w.desktops = [platform.currentDesktop()];
            }
        },
    };
}

function connectSignal(sig, fn) {
    if (sig && typeof sig.connect === "function") sig.connect(fn);
}

function disconnectSignal(sig, fn) {
    try {
        if (sig && typeof sig.disconnect === "function") sig.disconnect(fn);
    } catch (e) {
        // The window may already be gone.
    }
}

// ---------------------------------------------------------------------------
// StageManager
//
// Data model:
//   stage    = { id, ctx, members: [windowId, ...] (most recently used first), lastUsed }
//   ctx      = "<outputName>|<virtualDesktopId>": a stage lives in one ctx.
//              Every (output, desktop) pair has its own stage list and active stage.
//   active   = Map<ctx, stageId>
//   affinity = Map<resourceClass, token> — remembers which app classes were
//              grouped together, so new windows of those apps rejoin the stage.
//
// Invariant: in every ctx only members of the active stage are visible. A ctx
// may instead have no active stage ("stashed": the desktop was clicked), in
// which case all of its stages sit in the strip.
// ---------------------------------------------------------------------------
export class StageManager {
    constructor(platform, config, persisted, tilingState) {
        this.platform = platform;
        this.config = Object.assign(defaultConfig(), config || {});
        this.hider = createHider(this.config.strategy, platform);

        this.stages = new Map();
        this.windowStage = new Map(); // managed window id -> stage id
        this.windows = new Map(); // id -> window, every managed window
        this.active = new Map(); // ctx -> stage id
        this.affinity = new Map(); // resourceClass -> group token
        this.adjusted = new Set(); // ids of maximized windows we moved for the strip
        this.pendingPlacement = new Map(); // new window id -> settle ticks left
        this.pendingPlacementScheduled = new Set();
        this.placing = false;
        this.tileResizeDrag = null; // active interactive resize of a tiled window
        this.gutterDrag = null; // active drag of a gutter between tiled windows
        this.stashed = new Set(); // ctxs whose stages were all sent to the strip
        this.above = new Map(); // id -> window the strip must stay clear of
        this.connections = new Map(); // id -> [[signal, handler], ...]

        // Tiling layout presets/custom grids and the active one. Persisted by
        // QML outside kwinrc because scripts cannot write kwinrc themselves.
        this.tilingLayouts = normalizeTilingLayouts(tilingState && tilingState.layouts);
        this.tilingLayoutId = "grid";
        if (tilingState && typeof tilingState.activeId === "string") {
            for (const l of this.tilingLayouts) {
                if (l.id === tilingState.activeId) {
                    this.tilingLayoutId = l.id;
                    break;
                }
            }
        }
        this.snapPreview = null; // { output, windowId, cellIndex, rect }
        this.snapping = false;

        this.clock = 0;
        this.nextStageId = 1;
        this.nextToken = 1;
        this.busy = 0;
        this.reconcilePending = false;
        this.listeners = [];

        if (persisted && typeof persisted === "object") {
            for (const cls in persisted) {
                const t = parseInt(persisted[cls], 10);
                if (isNaN(t)) continue;
                this.affinity.set(cls, t);
                this.nextToken = Math.max(this.nextToken, t + 1);
            }
        }
    }

    // ----- observers -------------------------------------------------------
    onChanged(fn) {
        this.listeners.push(fn);
    }

    emit(what) {
        for (const fn of this.listeners) {
            try {
                fn(what);
            } catch (e) {
                this.platform.log("listener failed: " + e);
            }
        }
    }

    // ----- lifecycle -------------------------------------------------------
    start() {
        this.hider.cleanupStale();
        const all = this.platform.windows();
        for (const w of all) this.track(w);
        for (const w of all) this.trackAbove(w);
        for (const w of all) if (classify(w, this.platform) === "manage") this.adopt(w);

        // Initial active stage per ctx: the focused window's stage where it
        // applies, otherwise the stage owning the topmost visible window.
        const aw = this.managedRoot(this.platform.activeWindow());
        const picked = new Map();
        if (aw) {
            const st = this.stageOfWindow(aw);
            if (st) picked.set(st.ctx, st.id);
        }
        const stack = this.platform.stackingOrder(); // bottom -> top
        for (let i = stack.length - 1; i >= 0; i--) {
            const id = this.platform.id(stack[i]);
            const sid = this.windowStage.get(id);
            if (sid === undefined || stack[i].minimized) continue;
            const st = this.stages.get(sid);
            if (st && !picked.has(st.ctx)) picked.set(st.ctx, sid);
        }
        for (const [ctx, sid] of picked) {
            const focus = aw && this.windowStage.get(this.platform.id(aw)) === sid ? aw : null;
            this.switchTo(sid, { focus: focus, noFocus: true });
        }
        this.emit("start");
    }

    // Disabling or unloading the script must leave the desktop as we found it:
    // every hidden window visible again and every shrunk one re-maximized.
    shutdown() {
        for (const [, list] of this.connections) {
            for (const [sig, fn] of list) disconnectSignal(sig, fn);
        }
        this.connections.clear();
        const ws = [];
        for (const [, w] of this.windows) ws.push(w);
        this.hider.restoreAll(ws);
        for (const id of this.adjusted) {
            const w = this.windows.get(id);
            if (w) this.platform.remaximize(w);
        }
        this.adjusted.clear();
        this.pendingPlacement.clear();
        this.pendingPlacementScheduled.clear();
        this.tileResizeDrag = null;
        this.gutterDrag = null;
        this.listeners = [];
    }

    // ----- tracking --------------------------------------------------------
    track(w) {
        const id = this.platform.id(w);
        if (this.windows.has(id)) return;
        if (classify(w, this.platform) !== "manage") return;
        // Decided once when the window opens: setting "keep above" on a staged
        // window later does not pull it out of its stage.
        if (this.config.floatFixedSize && isFloating(w)) {
            this.addAbove(w);
            return;
        }
        this.windows.set(id, w);
        const reconcile = () => this.scheduleReconcile();
        const list = [
            [w.outputChanged, reconcile],
            [w.desktopsChanged, reconcile],
            [w.activitiesChanged, reconcile],
            [w.skipTaskbarChanged, reconcile],
            // Deliberately no clearance after interactiveMoveResizeFinished: if
            // you park a window over the strip yourself, the strip slides away.
            [w.interactiveMoveResizeStarted, () => this.onInteractiveMoveResizeStarted(w)],
            [w.interactiveMoveResizeFinished, () => this.onInteractiveMoveResizeFinished(w)],
            [w.interactiveMoveResizeStepped, geometry => this.onWindowMoveStepped(w, geometry)],
            [w.frameGeometryChanged, () => this.onWindowGeometryChanged(w)],
            [w.minimizedChanged, () => this.onMinimizedChanged(w)],
            [w.maximizedChanged, () => {
                this.scheduleClearance(w);
                this.reconsiderNewWindow(w);
            }],
            [w.fullScreenChanged, () => {
                this.scheduleClearance(w);
                this.emit("fullscreen");
            }],
        ];
        for (const [sig, fn] of list) connectSignal(sig, fn);
        this.connections.set(id, list);
    }

    untrack(w) {
        const id = this.platform.id(w);
        const list = this.connections.get(id);
        if (list) for (const [sig, fn] of list) disconnectSignal(sig, fn);
        this.connections.delete(id);
        this.windows.delete(id);
        this.adjusted.delete(id);
        this.pendingPlacement.delete(id);
        this.pendingPlacementScheduled.delete(id);
        this.hider.forget(w);
    }

    // Place a managed window in a stage: when the new-window policy says to
    // join the shown stage, that wins even if the same app already has a stage
    // elsewhere (e.g. Super+E opening Dolphin should stay on the current
    // stage). With skipClassGroup set, a new window does not fall back to an
    // existing same-app stage either (e.g. while all stages are stashed and the
    // app opens on a bare desktop). Otherwise join the app's existing stage,
    // or start a fresh one.
    adopt(w, joinCurrent, skipClassGroup) {
        const id = this.platform.id(w);
        if (!this.windows.has(id)) return null; // not tracked (floating)
        if (this.windowStage.has(id)) return this.stages.get(this.windowStage.get(id));
        const ctx = this.effectiveCtx(w);
        if (ctx === null) return null; // on all desktops, or no output yet
        let st = null;
        let joinedCurrent = false;
        if (joinCurrent) {
            const active = this.stages.get(this.active.get(ctx));
            if (active && active.ctx === ctx) {
                st = active;
                joinedCurrent = true;
            }
        }
        if (!st && !skipClassGroup && this.config.groupByClass) {
            const token = this.affinity.get(w.resourceClass);
            if (token !== undefined) st = this.findStageByToken(ctx, token, id);
            if (!st) st = this.findStageByClass(ctx, w.resourceClass, id);
        }
        if (!st) st = this.newStage(ctx);
        st.members.unshift(id);
        st.layoutDirty = true;
        this.windowStage.set(id, st.id);
        if (joinedCurrent) this.unifyAffinity(st);
        return st;
    }

    newStage(ctx) {
        const st = {
            id: this.nextStageId++, ctx: ctx, members: [], lastUsed: ++this.clock,
            layoutDirty: true,
            // null = follow config.stageLayout; explicit keep/cascade/tile can
            // be set for this stage alone by the strip's Tiling layouts panel.
            layoutMode: null,
            // Tile position bookkeeping: window id -> cell index for the active
            // tiling layout, plus the layout/count it belongs to.
            tileAssignments: new Map(), tileLayoutId: null, tileCount: 0,
            tileLayout: null,
            // Manually adjusted cell rectangles (normalized 0..1) from
            // resizing a tiled window or dragging a gutter; null = use the
            // named layout as-is.
            tileCells: null,
            // Geometry each window had before this stage entered Tile mode, so
            // Untile can restore the original sizes before cascading.
            preTileGeometry: new Map(),
            // Cascade position bookkeeping: window id -> slot, and next free slot.
            cascadeSlots: new Map(), cascadeNext: 0,
        };
        this.stages.set(st.id, st);
        return st;
    }

    deleteStage(st) {
        this.stages.delete(st.id);
        if (this.active.get(st.ctx) === st.id) this.active.delete(st.ctx);
    }

    removeMember(st, id) {
        const i = st.members.indexOf(id);
        if (i >= 0) {
            st.members.splice(i, 1);
            if (st.cascadeSlots) {
                st.cascadeSlots.delete(id);
                if (!st.cascadeSlots.size) st.cascadeNext = 0;
            }
            if (st.tileAssignments) st.tileAssignments.delete(id);
            if (st.preTileGeometry) st.preTileGeometry.delete(id);
            st.layoutDirty = true;
            this.scheduleLayout(st);
        }
        this.windowStage.delete(id);
    }

    findStageByToken(ctx, token, exceptId) {
        let best = null;
        for (const [, st] of this.stages) {
            if (st.ctx !== ctx) continue;
            // A stage holding a window the user minimized is parked in the
            // strip; new windows of a grouped app join the group's stage.
            if (st.detached) continue;
            const hit = st.members.some(m => {
                if (m === exceptId) return false;
                const mw = this.windows.get(m);
                return mw && this.affinity.get(mw.resourceClass) === token;
            });
            if (hit && (!best || st.lastUsed > best.lastUsed)) best = st;
        }
        return best;
    }

    // Most recently used stage of this ctx that already holds a window of the
    // same application. Parked ("detached") stages are skipped: a window the
    // user minimized by hand stays in the strip instead of being pulled back.
    findStageByClass(ctx, cls, exceptId) {
        if (!cls) return null;
        let best = null;
        for (const [, st] of this.stages) {
            if (st.ctx !== ctx || st.detached) continue;
            const hit = st.members.some(m => {
                if (m === exceptId) return false;
                const mw = this.windows.get(m);
                return mw && mw.resourceClass === cls;
            });
            if (hit && (!best || st.lastUsed > best.lastUsed)) best = st;
        }
        return best;
    }

    // Most recently used parked ("detached") stage of this ctx that already
    // holds a window of the same application. Used so that sequentially
    // minimized same-app windows share one parked tile instead of each getting
    // its own. New windows still never join a parked stage (see findStageByClass
    // and adopt): this only affects windows the user minimizes by hand.
    findDetachedStageByClass(ctx, cls, exceptId) {
        if (!cls) return null;
        let best = null;
        for (const [, st] of this.stages) {
            if (st.ctx !== ctx || !st.detached) continue;
            const hit = st.members.some(m => {
                if (m === exceptId) return false;
                const mw = this.windows.get(m);
                return mw && mw.resourceClass === cls;
            });
            if (hit && (!best || st.lastUsed > best.lastUsed)) best = st;
        }
        return best;
    }

    // ----- queries ---------------------------------------------------------
    ctxOf(w) {
        const out = this.platform.outputName(w);
        const desk = this.platform.desktopIdOf(w);
        if (!out || desk === null || desk === undefined) return null;
        // Activity (KDE "workstation") is part of the context when KWin reports
        // one, so stages and the strip are per activity as well as per desktop.
        const cur = this.platform.currentActivityId();
        if (!cur) return out + "|" + desk;
        const act = this.platform.activityIdOf(w);
        if (act === null) return null; // on all activities: leave alone
        return out + "|" + desk + "|" + (act || cur);
    }

    // Like ctxOf, but sees through our own hiding (a window parked on the
    // hidden desktop still belongs to its original desktop) and ignores
    // windows mid-drag so a stage does not split while being moved.
    effectiveCtx(w) {
        const id = this.platform.id(w);
        const sid = this.windowStage.get(id);
        if (sid !== undefined && (w.move || w.resize)) return this.stages.get(sid).ctx;
        const orig = this.hider.originalDesktopId(w);
        const cur = this.platform.currentActivityId();
        if (orig === undefined) return this.ctxOf(w);
        const out = this.platform.outputName(w);
        if (!out || orig === null) return null;
        if (!cur) return out + "|" + orig;
        const act = this.platform.activityIdOf(w);
        if (act === null) return null;
        return out + "|" + orig + "|" + (act || cur);
    }

    currentCtx(outputName) {
        const base = outputName + "|" + this.platform.currentDesktopId(outputName);
        const cur = this.platform.currentActivityId();
        return cur ? base + "|" + cur : base;
    }

    stageOfWindow(w) {
        const sid = this.windowStage.get(this.platform.id(w));
        return sid === undefined ? null : this.stages.get(sid);
    }

    managedRoot(w) {
        if (!w) return null;
        const r = rootOf(w);
        return this.windowStage.has(this.platform.id(r)) ? r : null;
    }

    stagesIn(ctx) {
        const out = [];
        for (const [, st] of this.stages) if (st.ctx === ctx) out.push(st);
        out.sort((a, b) => b.lastUsed - a.lastUsed);
        return out;
    }

    // Non-active stages of a ctx, most recently used first: what the strip shows.
    recentStages(ctx) {
        const act = this.active.get(ctx);
        return this.stagesIn(ctx).filter(s => s.id !== act);
    }

    // View model for the strip on one output.
    stripStages(outputName) {
        const ctx = this.currentCtx(outputName);
        return this.recentStages(ctx)
            .slice(0, this.config.maxStages)
            .map(st => {
                const wins = st.members.map(m => this.windows.get(m)).filter(Boolean);
                return {
                    id: st.id,
                    // All windows: the tile stacks up to three while collapsed
                    // and splits into one thumbnail per window on hover.
                    windows: wins,
                    count: wins.length,
                    title: wins.length ? String(wins[0].captionNormal || wins[0].caption || "") : "",
                };
            });
    }

    // The strip lives in KWin's overlay layer (above fullscreen windows), so it
    // hides itself while the visible stage on its output has a fullscreen window.
    hasFullscreen(outputName) {
        const st = this.stages.get(this.active.get(this.currentCtx(outputName)));
        if (!st) return false;
        return st.members.some(m => {
            const w = this.windows.get(m);
            return w && w.fullScreen && !w.minimized;
        });
    }

    // What covers the strip column [x0, x1) on an output:
    //   0 nothing;
    //   1 a window of the shown stage (strip slides away and leaves a handle);
    //   2 a menu/popup/floating window (strip gets out of the way immediately).
    stripCover(outputName, x0, x1) {
        const hits = w => {
            const g = w.frameGeometry;
            return g.x < x1 - 0.5 && g.x + g.width > x0 + 0.5;
        };
        for (const [, w] of this.above) {
            if (!w.hidden && !w.minimized && this.platform.outputName(w) === outputName && hits(w)) return 2;
        }
        const st = this.stages.get(this.active.get(this.currentCtx(outputName)));
        if (!st) return 0;
        const covered = st.members.some(m => {
            const w = this.windows.get(m);
            if (!w || w.minimized || this.hider.isHidden(w)) return false;
            return hits(w) || this.platform.transientsOf(w).some(t => !t.minimized && hits(t));
        });
        return covered ? 1 : 0;
    }

    trackAbove(w) {
        if (isPopupLike(w, this.platform)) this.addAbove(w);
    }

    // Windows the strip must stay clear of: menus/popups and floating windows.
    addAbove(w) {
        const id = this.platform.id(w);
        if (this.above.has(id)) return;
        const fn = () => this.emit("geometry");
        const list = [[w.frameGeometryChanged, fn], [w.minimizedChanged, fn]];
        for (const [sig, f] of list) connectSignal(sig, f);
        this.above.set(id, w);
        this.connections.set(id, list);
        this.emit("geometry");
    }

    groupFor(w) {
        return [w].concat(this.platform.transientsOf(w));
    }

    // ----- switching -------------------------------------------------------
    // opts.focus:   window to activate afterwards (default: stage's most recent visible window)
    // opts.noFocus: leave focus alone unless opts.focus is given
    switchTo(stageId, opts) {
        opts = opts || {};
        const st = this.stages.get(stageId);
        if (!st) return;
        this.busy++;
        try {
            // Show the target first and hide everything else second, so the
            // desktop never flashes through in between. Every window of the
            // shown stage must end up visible: windows the user minimized by
            // hand (a stage picked from the strip, or one dragged into the
            // shown stage) are restored along with the ones our hider holds.
            for (let i = st.members.length - 1; i >= 0; i--) {
                const w = this.windows.get(st.members[i]);
                if (!w) continue;
                this.hider.show(this.groupFor(w));
                if (w.minimized) w.minimized = false;
                this.platform.raise(w);
            }
            const members = st.members.map(m => this.windows.get(m)).filter(Boolean);
            for (const w of members) this.scheduleClearance(w);

            for (const other of this.stagesIn(st.ctx)) {
                if (other.id === st.id) continue;
                for (const m of other.members) {
                    const w = this.windows.get(m);
                    if (w) this.hider.hide(this.groupFor(w));
                }
            }
            this.active.set(st.ctx, st.id);
            this.stashed.delete(st.ctx);
            delete st.detached; // explicitly picked again: a normal stage
            st.lastUsed = ++this.clock;
            this.scheduleLayout(st);

            let focus = opts.focus || null;
            if (!focus && !opts.noFocus) {
                for (const m of st.members) {
                    const w = this.windows.get(m);
                    if (w && !w.minimized) {
                        focus = w;
                        break;
                    }
                }
            }
            if (focus && this.platform.activeWindow() !== focus) this.platform.activate(focus);
        } finally {
            // Showing/hiding makes KWin emit windowActivated/minimizedChanged,
            // some of it after we return. Stay busy until the event loop turns.
            this.platform.defer(() => {
                this.busy--;
            });
        }
        this.emit("switch");
    }

    // Pick one particular window of a stage (clicking its card in a split,
    // hovered grouped tile): switch to the stage and focus that window.
    switchToWindow(stageId, win) {
        const st = this.stages.get(stageId);
        if (!st) return false;
        let w = win ? this.managedRoot(win) : null;
        if (w && this.stageOfWindow(w) !== st) w = null;
        if (!w) {
            this.switchTo(stageId);
            return true;
        }
        const id = this.platform.id(w);
        const i = st.members.indexOf(id);
        if (i > 0) {
            st.members.splice(i, 1);
            st.members.unshift(id);
        }
        this.switchTo(st.id, { focus: w });
        return true;
    }

    // Clicking the desktop: send the shown stage to the strip so the desktop is
    // clear. The ctx then has no active stage until one is picked.
    stash(ctx) {
        const st = this.stages.get(this.active.get(ctx));
        this.stashed.add(ctx);
        if (!st) return;
        this.hideAllIn(ctx);
        this.active.delete(ctx);
        st.lastUsed = ++this.clock;
        this.emit("stash");
    }

    // Clicking the desktop part of the strip column: on Wayland the strip
    // window sits above the desktop there, so it forwards the click as a
    // desktop click instead of leaving the stage up.
    desktopClicked(outputName) {
        if (!outputName) return false;
        const ctx = this.currentCtx(String(outputName));
        if (!this.active.has(ctx)) return false;
        this.stash(ctx);
        return true;
    }

    hideAllIn(ctx) {
        this.busy++;
        try {
            for (const st of this.stagesIn(ctx)) {
                for (const m of st.members) {
                    const w = this.windows.get(m);
                    if (w) this.hider.hide(this.groupFor(w));
                }
            }
        } finally {
            this.platform.defer(() => {
                this.busy--;
            });
        }
    }

    switchToPrevious(outputName) {
        const ctx = this.ctxForCommand(outputName);
        if (!ctx) return;
        const prev = this.recentStages(ctx)[0];
        if (prev) this.switchTo(prev.id);
    }

    // Cycle through the ctx's stages in creation order. Useful from the keyboard.
    cycleStages(outputName) {
        const ctx = this.ctxForCommand(outputName);
        if (!ctx) return;
        const list = [];
        for (const [, st] of this.stages) if (st.ctx === ctx) list.push(st);
        if (!list.length) return;
        list.sort((a, b) => a.id - b.id);
        const cur = this.active.get(ctx);
        let idx = -1;
        for (let i = 0; i < list.length; i++) if (list[i].id === cur) idx = i;
        const next = list[(idx + 1 + list.length) % list.length];
        if (next) this.switchTo(next.id);
    }

    ctxForCommand(outputName) {
        const aw = this.managedRoot(this.platform.activeWindow());
        if (aw) {
            const st = this.stageOfWindow(aw);
            if (st) return st.ctx;
        }
        return outputName ? this.currentCtx(outputName) : null;
    }

    // ----- grouping --------------------------------------------------------
    // Move the active window into the most recently used other stage of its
    // ctx, then switch there so the new group is on screen.
    addActiveToPrevious() {
        const w = this.managedRoot(this.platform.activeWindow());
        if (!w) return false;
        const id = this.platform.id(w);
        const from = this.stageOfWindow(w);
        if (!from) return false;
        const to = this.recentStages(from.ctx).find(s => s.id !== from.id);
        if (!to) return false;
        this.moveWindow(id, from, to);
        this.platform.log("window added to stage " + to.id + " (grouped)");
        this.switchTo(to.id, { focus: w });
        return true;
    }

    // Window id to act on within a stage: the given window if it belongs to the
    // stage, otherwise the stage's front (most recent) window.
    memberIdFor(st, win) {
        let id = st.members[0];
        if (win) {
            const root = this.managedRoot(win) || win;
            const wid = this.platform.id(root);
            if (st.members.indexOf(wid) >= 0) id = wid;
        }
        return id;
    }

    // Drag a strip thumbnail onto the current stage: the selected window of
    // `srcId` joins the active stage of the same ctx.
    mergeIntoActive(srcId, win) {
        const src = this.stages.get(srcId);
        if (!src) return false;
        const dst = this.stages.get(this.active.get(src.ctx));
        if (dst === src) return false;
        if (!dst) {
            // Nothing on screen (desktop was clicked): dropping just shows it.
            this.switchTo(src.id);
            return true;
        }
        // Drag transfers only the selected window (the card under the pointer
        // in an expanded grouped tile), defaulting to the front window of the
        // dragged stack. The rest of the stack stays where it was, so dragging
        // a grouped tile moves a single window into the shown stage instead of
        // importing the entire stack.
        const frontId = this.memberIdFor(src, win);
        const front = this.windows.get(frontId) || null;
        this.moveWindow(frontId, src, dst);
        this.platform.log("window moved from stage " + src.id + " to stage " + dst.id);
        this.switchTo(dst.id, { focus: front });
        return true;
    }

    // Drag a strip thumbnail onto another strip tile: the selected window of
    // `srcId` joins `dstId`. Unlike mergeIntoActive this does not switch stages,
    // so tiles can be grouped with each other while everything stays in the
    // strip (e.g. dragging a parked minimized tile back into its app's stack).
    mergeIntoStage(srcId, dstId, win) {
        const src = this.stages.get(srcId);
        const dst = this.stages.get(dstId);
        if (!src || !dst || src === dst || src.ctx !== dst.ctx) return false;
        const id = this.memberIdFor(src, win);
        this.moveWindow(id, src, dst);
        dst.lastUsed = ++this.clock;
        this.platform.log("window moved from stage " + src.id + " to stage " + dst.id);
        this.emit("merge");
        return true;
    }

    // Drag a card out of a group onto empty strip space: the selected window
    // leaves its stage and gets a stage of its own in the strip.
    separateWindow(srcId, win) {
        const src = this.stages.get(srcId);
        if (!src || src.members.length < 2) return false;
        const id = this.memberIdFor(src, win);
        this.removeMember(src, id);
        const ns = this.newStage(src.ctx);
        ns.members.push(id);
        ns.detached = src.detached; // a parked tile stays parked when split
        this.windowStage.set(id, ns.id);
        ns.lastUsed = ++this.clock;
        this.platform.log("window split into stage " + ns.id);
        this.emit("merge");
        return true;
    }

    // Pull the active window out into a stage of its own; it goes to the top of
    // the strip while the rest of its old stage stays on screen.
    splitActive() {
        const w = this.managedRoot(this.platform.activeWindow());
        if (!w) return false;
        const from = this.stageOfWindow(w);
        if (!from || from.members.length < 2) return false;
        const id = this.platform.id(w);
        this.removeMember(from, id);
        const st = this.newStage(from.ctx);
        st.members.push(id);
        this.windowStage.set(id, st.id);
        if (this.affinity.delete(w.resourceClass)) this.emit("affinity");
        this.platform.log("window split into stage " + st.id);
        this.switchTo(from.id);
        return true;
    }

    moveWindow(id, from, to) {
        const preTile = from.preTileGeometry ? from.preTileGeometry.get(id) : null;
        this.removeMember(from, id);
        to.members.unshift(id);
        to.layoutDirty = true;
        this.windowStage.set(id, to.id);
        if (preTile && this.stageLayoutMode(to) === StageLayout.Tile) {
            if (!to.preTileGeometry) to.preTileGeometry = new Map();
            if (!to.preTileGeometry.has(id)) to.preTileGeometry.set(id, preTile);
        }
        if (!from.members.length) this.deleteStage(from);
        this.unifyAffinity(to);
    }

    // With similar-app grouping on, stages in a ctx that hold windows of the
    // same application are brought together (e.g. a window moved to another
    // output or desktop where its app already has a stage). A stage that was
    // already in the context keeps its identity over one that just moved in;
    // among equals the most recently used stage wins. Parked (detached) stages
    // are left alone.
    mergeSameClassStages(ctx, landed) {
        if (!this.config.groupByClass) return false;
        landed = landed || new Set();
        let merged = false;
        const ordered = this.stagesIn(ctx).filter(st => !st.detached).sort((a, b) => {
            const la = landed.has(a.id) ? 0 : 1;
            const lb = landed.has(b.id) ? 0 : 1;
            if (la !== lb) return lb - la;
            return b.lastUsed - a.lastUsed;
        });
        const targetByClass = new Map();
        for (const st of ordered) {
            for (const id of st.members) {
                const w = this.windows.get(id);
                const cls = w && w.resourceClass;
                if (cls && !targetByClass.has(cls)) targetByClass.set(cls, st);
            }
        }
        for (const st of ordered) {
            if (!this.stages.has(st.id)) continue;
            for (const id of st.members.slice()) {
                const w = this.windows.get(id);
                const cls = w && w.resourceClass;
                if (!cls) continue;
                const target = targetByClass.get(cls);
                if (target && target !== st && this.stages.has(target.id) && this.stages.has(st.id)) {
                    this.moveWindow(id, st, target);
                    merged = true;
                }
            }
        }
        return merged;
    }

    // All app classes in a stage share one token, so a new window of any of
    // those classes joins this stage instead of starting its own.
    unifyAffinity(st) {
        const classes = [];
        for (const m of st.members) {
            const w = this.windows.get(m);
            if (w && w.resourceClass && classes.indexOf(w.resourceClass) < 0) classes.push(w.resourceClass);
        }
        if (classes.length < 2) return;
        let token;
        for (const c of classes) if (this.affinity.has(c)) token = this.affinity.get(c);
        if (token === undefined) token = this.nextToken++;
        const old = new Set();
        for (const c of classes) if (this.affinity.has(c)) old.add(this.affinity.get(c));
        for (const [c, t] of this.affinity) if (old.has(t)) this.affinity.set(c, token);
        for (const c of classes) this.affinity.set(c, token);
        this.emit("affinity");
    }

    exportAffinity() {
        const o = {};
        for (const [c, t] of this.affinity) o[c] = t;
        return o;
    }

    // ----- events ----------------------------------------------------------
    onWindowAdded(w) {
        this.trackAbove(w);
        this.track(w);
        if (classify(w, this.platform) !== "manage") return;
        const joinPolicy = this.config.newWindowPolicy === 1;
        const joinCurrent = joinPolicy && !w.minimized;
        // A fresh app window must not get pulled into an old same-app stage
        // from the strip while the desktop is in minimized/stashed mode (no
        // shown stage), when it opens minimized, or under the join-current
        // policy where the shown stage takes precedence instead.
        const ctx = this.effectiveCtx(w);
        const active = ctx !== null ? this.stages.get(this.active.get(ctx)) : null;
        const noActiveStage = !active || active.ctx !== ctx;
        const skipClassGroup = joinPolicy || w.minimized || noActiveStage;
        const st = this.adopt(w, joinCurrent, skipClassGroup);
        if (!st) return;
        if (st.members.length > 1) this.platform.log("new window joined stage " + st.id);
        if (w.minimized) {
            // Started minimized: file it under its stage, leave it alone.
            this.emit("added");
            return;
        }
        this.switchTo(st.id, { focus: w });
        const mode = this.stageLayoutMode(st);
        if (mode === StageLayout.Keep) {
            // Keep mode leaves placement to KWin, so centre new windows there.
            if (this.config.centerNewWindows) this.trackNewWindowPlacement(w);
        } else if (mode === StageLayout.Cascade && this.layoutable(w)) {
            // Cascade positions new windows itself, centred in the stage area
            // plus the next 64 px diagonal cascade step, and keeps re-applying
            // it briefly because KWin can overwrite placement after windowAdded.
            const id = this.platform.id(w);
            if (!st.cascadeSlots.has(id)) {
                const slot = st.cascadeNext++;
                st.cascadeSlots.set(id, slot);
                this.trackNewWindowPlacement(w, this.cascadeRectFor(w, slot));
            }
        }
        this.scheduleClearance(w);
    }

    onWindowRemoved(w) {
        const id = this.platform.id(w);
        if (this.above.delete(id)) {
            this.untrack(w);
            this.emit("geometry");
            return;
        }
        const st = this.stageOfWindow(w);
        this.untrack(w);
        if (!st) return;
        this.removeMember(st, id);
        if (st.members.length) {
            this.emit("removed");
            return;
        }
        const wasActive = this.active.get(st.ctx) === st.id;
        this.deleteStage(st);
        if (wasActive) {
            const next = this.stagesIn(st.ctx)[0];
            if (next) {
                this.switchTo(next.id);
                return;
            }
        }
        this.emit("removed");
    }

    onWindowActivated(w) {
        if (this.busy || !w) return;
        if (w.desktopWindow) {
            // KWin activates the desktop window when the wallpaper is clicked
            // (and when nothing else is left to focus).
            const out = this.platform.outputName(w);
            if (out) this.stash(this.currentCtx(out));
            return;
        }
        const r = this.managedRoot(w);
        if (!r) return;
        const id = this.platform.id(r);
        const st = this.stageOfWindow(r);
        if (!st) return;
        // Keep per-stage recency so the strip shows the last-used window on top.
        const i = st.members.indexOf(id);
        if (i > 0) {
            st.members.splice(i, 1);
            st.members.unshift(id);
        }
        if (this.active.get(st.ctx) === st.id) {
            this.emit("focus");
            return;
        }
        if (this.config.autoSwitch) {
            this.switchTo(st.id, { focus: w });
        } else {
            // Auto-switch off: let the window show on top of the current stage
            // without changing membership. It hides again on the next switch.
            this.hider.show(this.groupFor(r));
        }
    }

    onMinimizedChanged(w) {
        if (this.busy) return;
        this.emit("geometry");
        const st = this.stageOfWindow(w);
        if (!st) return; // floating / ignored window: not ours to manage
        if (!w.minimized) {
            // Restored by someone else (taskbar, Overview, another script, a
            // notification): treat it as a request for this window, same as
            // focusing it. Windows we hid ourselves are forgotten first;
            // windows the user minimized by hand are not in the hider.
            if (this.hider.kind === Strategy.Minimize && this.hider.isHidden(w))
                this.hider.forget(w);
            const r = this.managedRoot(w);
            const rst = r ? this.stageOfWindow(r) : null;
            if (rst && this.active.get(rst.ctx) !== rst.id) {
                // A window the user minimized from a multi-window stage was
                // parked in its own detached stage so the rest of the stage
                // could stay on screen. Detached stages are excluded from
                // class grouping while parked, but when the window itself is
                // restored it should rejoin its application's group instead of
                // being left alone in its own stage.
                if (rst.detached && this.config.groupByClass && r.resourceClass) {
                    const id = this.platform.id(r);
                    const group = this.findStageByClass(rst.ctx, r.resourceClass, id);
                    if (group) {
                        this.moveWindow(id, rst, group);
                        this.platform.log(
                            "minimized window regrouped with stage " + group.id
                        );
                        this.switchTo(group.id, { focus: w });
                        return;
                    }
                }
                this.onWindowActivated(w);
            }
            return;
        }
        // The user minimized a window. One we already hid ourselves is not a
        // user action; one outside the shown stage keeps its place.
        if (this.hider.kind === Strategy.Minimize && this.hider.isHidden(w)) return;
        if (this.active.get(st.ctx) !== st.id) return;
        this.minimizeToStrip(w, st);
    }

    // A window the user minimized goes back to KStage: it leaves the
    // desktop and shows up as a thumbnail in the strip. If other windows of the
    // shown stage remain, the minimized window splits off into a stage of its
    // own and the rest stays on screen. If it was the last thing visible on the
    // shown stage, the whole stage moves to the strip and the most recent other
    // stage with something to show takes over (or the desktop stays empty).
    minimizeToStrip(w, st) {
        const id = this.platform.id(w);
        const ctx = st.ctx;
        const cls = w.resourceClass;
        const wasActive = this.platform.activeWindow() === w;
        const others = st.members.filter(m => {
            if (m === id) return false;
            const o = this.windows.get(m);
            return o && !o.minimized;
        });
        // Sequentially minimized windows of the same application should share a
        // single parked tile instead of each getting its own. If a hand-parked
        // (detached) stage of this application already exists in this context,
        // the minimized window joins it. This applies whether or not this was
        // the last visible window of its stage. New windows opened later still
        // never join a parked stage (see findStageByClass / adopt).
        const parked = cls ? this.findDetachedStageByClass(ctx, cls, id) : null;
        if (parked) {
            this.removeMember(st, id);
            parked.members.unshift(id);
            parked.layoutDirty = true;
            this.windowStage.set(id, parked.id);
            parked.lastUsed = ++this.clock;
            if (!st.members.length) this.deleteStage(st);
            this.platform.log("minimized window joined parked stage " + parked.id);
            if (wasActive) {
                const focus = others.map(m => this.windows.get(m)).find(o => o && !o.minimized);
                if (focus) this.platform.activate(focus);
            }
            this.emit("minimized");
            return;
        }
        if (others.length) {
            // Split the minimized window off into a stage of its own and keep
            // the rest of the shown stage where it is.
            this.removeMember(st, id);
            const ns = this.newStage(ctx);
            ns.members.push(id);
            ns.detached = true; // leave class grouping with the shown stage
            this.windowStage.set(id, ns.id);
            ns.lastUsed = ++this.clock;
            this.platform.log("minimized window moved to the strip");
            if (wasActive) {
                const focus = others.map(m => this.windows.get(m)).find(o => o && !o.minimized);
                if (focus) this.platform.activate(focus);
            }
            this.emit("minimized");
            return;
        }
        // The whole shown stage moves to the strip.
        this.active.delete(ctx);
        st.lastUsed = ++this.clock;
        const next = this.stagesIn(ctx).find(s => s.id !== st.id && s.members.some(m => this.showable(this.windows.get(m))));
        this.platform.log("minimized stage moved to the strip");
        if (next) {
            this.switchTo(next.id);
        } else {
            // Nothing else to show: same state as after a desktop click.
            this.stashed.add(ctx);
            this.emit("minimized");
        }
    }

    // Could switchTo() put this window on screen? True for visible windows and
    // for windows our minimize hider is holding (which switchTo restores), false
    // for windows the user minimized by hand.
    showable(w) {
        if (!w) return false;
        if (this.hider.kind === Strategy.Minimize && this.hider.isHidden(w)) return true;
        return !w.minimized;
    }

    onCurrentDesktopChanged() {
        this.emit("desktop");
    }

    onScreensChanged() {
        this.scheduleReconcile();
        this.emit("screens");
    }

    // ----- reconcile: outputs / desktops / manageability changed -----------
    scheduleReconcile() {
        if (this.reconcilePending) return;
        this.reconcilePending = true;
        this.platform.defer(() => {
            this.reconcilePending = false;
            if (this.busy) {
                this.scheduleReconcile();
                return;
            }
            this.reconcile();
        });
    }

    reconcile() {
        const touched = new Set();
        const landed = new Set(); // stages that changed context

        for (const st of Array.from(this.stages.values())) {
            const groups = new Map(); // ctx -> [ids], keeping MRU order
            for (const id of st.members.slice()) {
                const w = this.windows.get(id);
                const ctx = w && classify(w, this.platform) === "manage" ? this.effectiveCtx(w) : null;
                if (ctx === null) {
                    // Pinned to all desktops, now skip-taskbar, etc. Stop managing.
                    this.removeMember(st, id);
                    if (w) this.hider.show(this.groupFor(w));
                    touched.add(st.ctx);
                    continue;
                }
                if (!groups.has(ctx)) groups.set(ctx, []);
                groups.get(ctx).push(id);
            }
            if (!st.members.length) {
                this.deleteStage(st);
                touched.add(st.ctx);
                continue;
            }
            if (groups.size === 1 && groups.has(st.ctx)) continue;

            // The group holding the stage's most recent window keeps the stage.
            const keepCtx = Array.from(groups.keys()).find(c => groups.get(c).indexOf(st.members[0]) >= 0);
            for (const [ctx, ids] of groups) {
                touched.add(ctx);
                if (ctx === keepCtx) continue;
                const ns = this.newStage(ctx);
                ns.lastUsed = st.lastUsed;
                for (const id of ids) {
                    this.removeMember(st, id);
                    ns.members.push(id);
                    this.windowStage.set(id, ns.id);
                }
            }
            if (keepCtx !== st.ctx) {
                touched.add(st.ctx);
                if (this.active.get(st.ctx) === st.id) this.active.delete(st.ctx);
                st.ctx = keepCtx;
                landed.add(st.id);
            }
        }

        // Windows we track but have not adopted yet (e.g. just unpinned from
        // all desktops).
        for (const [id, w] of this.windows) {
            if (this.windowStage.has(id) || classify(w, this.platform) !== "manage") continue;
            const st = this.adopt(w);
            if (st) touched.add(st.ctx);
        }

        // Similar-app grouping also applies when a stage just landed in a
        // context that already has a stage of the same application.
        if (this.config.groupByClass) {
            for (const ctx of Array.from(touched)) this.mergeSameClassStages(ctx, landed);
        }

        // Restore the one-visible-stage invariant wherever things moved.
        const aw = this.managedRoot(this.platform.activeWindow());
        const awStage = aw ? this.stageOfWindow(aw) : null;
        for (const ctx of touched) {
            let target = null;
            if (awStage && awStage.ctx === ctx) target = awStage.id;
            else if (this.stages.has(this.active.get(ctx))) target = this.active.get(ctx);
            else if (!this.stashed.has(ctx)) {
                const s = this.stagesIn(ctx)[0];
                if (s) target = s.id;
            }
            if (target !== null) {
                this.switchTo(target, { noFocus: true });
            } else {
                this.active.delete(ctx);
                this.hideAllIn(ctx);
            }
        }
        if (touched.size) this.emit("reconcile");
    }

    // ----- stage layout -----------------------------------------------------
    // Stages start dirty and membership changes mark them dirty again. The
    // layout is applied once the stage is actually on screen, so manual
    // adjustments survive ordinary switching until the membership changes.
    // Effective layout mode for one stage: an explicit per-stage choice made
    // in the Tiling layouts panel wins over the global StageLayout default.
    stageLayoutMode(st) {
        if (st && st.layoutMode !== null && st.layoutMode !== undefined) return st.layoutMode;
        return this.config.stageLayout;
    }

    scheduleLayout(st) {
        if (!st || this.stageLayoutMode(st) === StageLayout.Keep) return;
        if (!st.layoutDirty) return;
        this.platform.defer(() => this.applyStageLayout(st));
    }

    // A newly opened window in Keep mode is centred in the stage area (the
    // work area beside the strip, not the full screen), so it sits away from
    // the strip and does not hide it. Wide windows are fitted to the stage
    // area (or aligned away from the strip when fixed-size). Maximized and
    // quick-tiled new windows are also pulled out from under the strip. KWin
    // can apply placement/maximize a few event-loop turns after windowAdded,
    // so keep re-centring briefly until the geometry settles or the user moves
    // the window. Existing windows are never moved.
    trackNewWindowPlacement(w, target) {
        const id = this.platform.id(w);
        this.pendingPlacement.set(id, target || null);
        this.applyPendingPlacement(w, id);
        // KWin applies its own placement after windowAdded returns, so retry
        // over the next couple of seconds (also catching a late maximize).
        const delays = [30, 80, 180, 400, 900, 1600];
        for (const ms of delays) {
            this.platform.deferDelay(() => {
                if (!this.pendingPlacement.has(id)) return;
                const ww = this.windows.get(id);
                if (!ww || ww.deleted) {
                    this.pendingPlacement.delete(id);
                    return;
                }
                this.applyPendingPlacement(ww, id);
            }, ms);
        }
        this.platform.deferDelay(() => {
            this.pendingPlacement.delete(id);
        }, 1700);
    }

    applyPendingPlacement(w, id) {
        id = id || this.platform.id(w);
        if (!this.pendingPlacement.has(id)) return false;
        const target = this.pendingPlacement.get(id);
        if (target) return this.applyTargetGeometry(w, target);
        return this.placeNewWindow(w);
    }

    applyTargetGeometry(w, target) {
        if (!w || w.deleted || w.minimized || w.fullScreen) return false;
        const g = w.frameGeometry;
        if (g.x === target.x && g.y === target.y && g.width === target.width && g.height === target.height)
            return false;
        const prevPlacing = this.placing;
        this.placing = true;
        try {
            this.platform.setGeometry(w, {
                x: target.x, y: target.y, width: target.width, height: target.height,
            });
        } finally {
            this.placing = prevPlacing;
        }
        return true;
    }

    reconsiderNewWindow(w) {
        if (!w) return;
        const id = this.platform.id(w);
        if (!this.pendingPlacement.has(id)) return;
        this.schedulePendingPlacement(w);
    }

    schedulePendingPlacement(w) {
        const id = this.platform.id(w);
        if (this.pendingPlacementScheduled.has(id)) return;
        this.pendingPlacementScheduled.add(id);
        this.platform.defer(() => {
            this.pendingPlacementScheduled.delete(id);
            if (!this.pendingPlacement.has(id)) return;
            const ww = this.windows.get(id);
            if (!ww || ww.deleted) {
                this.pendingPlacement.delete(id);
                return;
            }
            this.applyPendingPlacement(ww, id);
        });
    }

    placeNewWindow(w) {
        if (!this.config.keepClear) return false;
        if (!w || w.deleted || w.minimized || w.fullScreen) return false;
        if (this.hider.isHidden(w)) return false;
        const edgeAttached = (w.maximizeMode & MAXIMIZE_HORIZONTAL) !== 0 || !!w.tile;
        if (!edgeAttached && !w.moveable) return false;
        const g = w.frameGeometry;
        const area = this.layoutAreaFor(w, StageLayout.Cascade);
        let width = g.width;
        if (width > area.width && w.resizeable) width = area.width;
        let x;
        if (edgeAttached) {
            x = area.x;
            if (width > area.width && this.config.stripOnRight)
                x = area.x + area.width - width;
        } else if (width > area.width) {
            // Fixed-size window wider than the strip-free area: keep its strip
            // side clear (the other side may extend past the work area).
            x = this.config.stripOnRight
                ? area.x + area.width - width
                : area.x;
        } else {
            x = area.x + Math.round((area.width - width) / 2);
        }
        if (x === g.x && width === g.width) return false;
        const prevPlacing = this.placing;
        this.placing = true;
        try {
            this.platform.setGeometry(w, { x: x, y: g.y, width: width, height: g.height });
        } finally {
            this.placing = prevPlacing;
        }
        if (edgeAttached && w.maximizeMode)
            this.adjusted.add(this.platform.id(w));
        return true;
    }

    // Side of the tiled work area touching the strip (only when the strip is
    // visible and windows are kept clear of it); drops that side's outer gap.
    tilingFlushSide() {
        if (!this.config.keepClear) return null;
        return this.config.stripOnRight ? "right" : "left";
    }

    layoutable(w) {
        if (!w || w.deleted || w.minimized) return false;
        if (w.fullScreen || w.maximizeMode || w.tile) return false;
        if (!w.moveable) return false;
        if (this.hider.isHidden(w)) return false;
        return true;
    }

    // The window's work area minus an edge reserve when the strip is shown
    // and windows are kept clear of it. Cascade and Tile stages (including a
    // lone window centred in Tile mode and newly opened windows) reserve the
    // full strip width and centre in the remaining area, so they sit slightly
    // away from the strip rather than on the screen centre and never hide it.
    // Keep mode only keeps the narrow 15 px edge margin for existing windows:
    // the visible strip overlays that margin and slides away to its handle when
    // a window reaches it; newly opened Keep-mode windows are still placed
    // clear of the strip (see placeNewWindow).
    layoutAreaFor(w, mode) {
        const a = this.platform.maximizeArea(w);
        let x = a.x;
        let width = a.width;
        const y = a.y;
        const height = a.height;
        if (this.config.keepClear) {
            // The stage area always reserves the strip column, even when the
            // strip itself is currently hidden. Cascade (and newly placed
            // windows) clear the full strip width. Tiled windows leave just the
            // configurable gap between their edge and the visible strip content
            // (the strip window has STRIP_PADDING transparent padding per
            // side); when the strip is hidden they still reserve its column.
            // Keep mode leaves existing windows alone with only the narrow edge
            // reserve; newly opened windows are centred in the stage area by
            // placeNewWindow.
            let reserve;
            if (mode === StageLayout.Tile) {
                reserve = this.config.stripVisible
                    ? Math.max(0, this.config.stripWidth - STRIP_PADDING + this.config.stageStripGap)
                    : this.config.stripWidth;
            } else if (mode === StageLayout.Cascade) {
                reserve = this.config.stripWidth;
            } else {
                reserve = this.config.stripVisible ? STRIP_WORKAREA_RESERVE : 0;
            }
            const sw = Math.min(reserve, Math.max(0, width - 1));
            if (this.config.stripOnRight) {
                width -= sw;
            } else {
                x += sw;
                width -= sw;
            }
        }
        return { x: x, y: y, width: width, height: height };
    }

    layoutWins(st) {
        const wins = [];
        // Oldest first: the newest/most recently moved window lands last.
        for (let i = st.members.length - 1; i >= 0; i--) {
            const w = this.windows.get(st.members[i]);
            if (this.layoutable(w)) wins.push(w);
        }
        return wins;
    }

    applyStageLayout(st) {
        if (!st) return;
        const mode = this.stageLayoutMode(st);
        if (mode === StageLayout.Keep) return;
        if (this.stages.get(st.id) !== st) return;
        if (this.active.get(st.ctx) !== st.id) return; // arrange when next shown
        st.layoutDirty = false;
        if (mode === StageLayout.Cascade) {
            this.applyCascadeLayout(st);
            return;
        }
        if (mode === StageLayout.Tile) {
            const wins = this.layoutWins(st);
            if (!wins.length) return;
            this.applyTileLayout(st, wins);
        }
    }

    // ----- tiling layouts, snapping and manual grid rearranging -------------
    currentTilingLayout(st) {
        const wanted = st && st.tileLayout ? st.tileLayout : this.tilingLayoutId;
        for (const l of this.tilingLayouts) {
            if (l.id === wanted) return l;
        }
        for (const l of this.tilingLayouts) {
            if (l.id === "grid") {
                if (!st) this.tilingLayoutId = "grid";
                return l;
            }
        }
        if (this.tilingLayouts.length) {
            if (!st) this.tilingLayoutId = this.tilingLayouts[0].id;
            return this.tilingLayouts[0];
        }
        return { id: "grid", name: "Grid", kind: "grid" };
    }

    listTilingLayouts() {
        const out = [];
        for (const l of this.tilingLayouts) {
            const copy = { id: l.id, name: l.name, kind: l.kind };
            if (l.kind === "custom" && Array.isArray(l.cells)) {
                copy.cells = l.cells.map(c => ({ x: c.x, y: c.y, w: c.w, h: c.h }));
            }
            out.push(copy);
        }
        return out;
    }

    exportTilingState() {
        return { layouts: this.listTilingLayouts(), activeId: this.tilingLayoutId };
    }

    resetStageTiling(st) {
        st.tileAssignments = new Map();
        st.tileLayoutId = null;
        st.tileCount = 0;
        st.tileCells = null;
        st.layoutDirty = true;
    }

    // The active stage of the current ctx for outputName; without an output
    // name (tests/headless) use the active window's output, then the most
    // recently used active stage.
    targetTilingStage(outputName) {
        let ctx = null;
        if (outputName) {
            ctx = this.currentCtx(String(outputName));
        } else {
            const aw = this.platform.activeWindow();
            const out = aw ? this.platform.outputName(aw) : "";
            if (out) ctx = this.currentCtx(out);
        }
        if (ctx !== null) return this.stages.get(this.active.get(ctx)) || null;
        let best = null;
        for (const [, sid] of this.active) {
            const st = this.stages.get(sid);
            if (st && (!best || st.lastUsed > best.lastUsed)) best = st;
        }
        return best;
    }

    activeStageFor(outputName) {
        return this.stages.get(this.active.get(this.currentCtx(String(outputName)))) || null;
    }

    effectiveTilingLayoutId(st) {
        return st && st.tileLayout ? st.tileLayout : this.tilingLayoutId;
    }

    isStageTiled(outputName) {
        const st = this.activeStageFor(outputName);
        return !!st && this.stageLayoutMode(st) === StageLayout.Tile;
    }

    activeTilingLayoutId(outputName) {
        const st = this.activeStageFor(outputName);
        if (st && this.stageLayoutMode(st) === StageLayout.Tile)
            return this.effectiveTilingLayoutId(st);
        return this.tilingLayoutId;
    }

    // Apply a tiling layout to the current stage only; other stages keep
    // their own mode and arrangement.
    selectTilingLayout(id, outputName) {
        let found = null;
        for (const l of this.tilingLayouts) {
            if (l.id === id) {
                found = l;
                break;
            }
        }
        if (!found) return false;
        const st = this.targetTilingStage(outputName);
        if (!st) return false;
        this.tilingLayoutId = found.id;
        this.snapPreview = null;
        st.layoutMode = StageLayout.Tile;
        st.tileLayout = found.id;
        this.resetStageTiling(st);
        this.scheduleLayout(st);
        this.emit("tiling");
        return true;
    }

    // Leave tile mode and re-cascade the current stage only. Sizes captured
    // before the stage first entered Tile mode are restored first, so Untile
    // returns windows to their original dimensions rather than the tiled ones.
    untile(outputName) {
        const st = this.targetTilingStage(outputName);
        if (!st) return false;
        this.snapPreview = null;
        st.layoutMode = StageLayout.Cascade;
        st.tileLayout = null;
        this.restorePreTileGeometry(st);
        st.cascadeSlots = new Map();
        st.cascadeNext = 0;
        this.resetStageTiling(st);
        this.scheduleLayout(st);
        this.emit("tiling");
        return true;
    }

    capturePreTileGeometry(st, wins) {
        if (!st.preTileGeometry) st.preTileGeometry = new Map();
        for (const w of wins) {
            const id = this.platform.id(w);
            if (st.preTileGeometry.has(id)) continue;
            const g = w.frameGeometry;
            st.preTileGeometry.set(id, { x: g.x, y: g.y, width: g.width, height: g.height });
        }
    }

    restorePreTileGeometry(st) {
        if (!st.preTileGeometry || !st.preTileGeometry.size) return;
        const prev = this.snapping;
        this.snapping = true;
        try {
            for (const id of st.members) {
                const saved = st.preTileGeometry.get(id);
                const w = this.windows.get(id);
                if (!saved || !w || !this.layoutable(w)) continue;
                this.platform.setGeometry(w, {
                    x: saved.x, y: saved.y, width: saved.width, height: saved.height,
                });
            }
        } finally {
            this.snapping = prev;
        }
        st.preTileGeometry.clear();
    }

    reorderTilingLayout(from, to) {
        const n = this.tilingLayouts.length;
        if (from === to || from < 0 || to < 0 || from >= n || to >= n) return false;
        const item = this.tilingLayouts.splice(from, 1)[0];
        this.tilingLayouts.splice(to, 0, item);
        this.emit("tiling");
        return true;
    }

    renameTilingLayout(id, name) {
        let found = null;
        for (const l of this.tilingLayouts) {
            if (l.id === id) {
                found = l;
                break;
            }
        }
        if (!found || found.kind !== "custom") return false;
        const clean = String(name === undefined || name === null ? "" : name).trim().slice(0, 40);
        if (!clean) return false;
        if (found.name !== clean) {
            found.name = clean;
            this.emit("tiling");
        }
        return true;
    }

    deleteTilingLayout(id) {
        let idx = -1;
        for (let i = 0; i < this.tilingLayouts.length; i++) {
            const l = this.tilingLayouts[i];
            if (l.id === id && l.kind === "custom") {
                idx = i;
                break;
            }
        }
        if (idx < 0) return false;
        const removed = this.tilingLayouts.splice(idx, 1)[0];
        let fallback = null;
        for (const l of this.tilingLayouts) {
            if (l.id === "grid") {
                fallback = l;
                break;
            }
        }
        if (!fallback) fallback = this.tilingLayouts.length ? this.tilingLayouts[0]
            : { id: "grid", name: "Grid", kind: "grid" };
        if (this.tilingLayoutId === removed.id) this.tilingLayoutId = fallback.id;
        this.snapPreview = null;
        for (const [, st] of this.stages) {
            if (st.tileLayout === removed.id) {
                st.tileLayout = fallback.id;
                this.resetStageTiling(st);
                if (this.active.get(st.ctx) === st.id) this.scheduleLayout(st);
            }
        }
        this.emit("tiling");
        return true;
    }

    // Capture the current stage's cell rectangles as a reusable layout.
    saveCustomTilingLayout(outputName) {
        const st = this.targetTilingStage(outputName);
        if (!st) return null;
        const wins = this.layoutWins(st);
        if (!wins.length) return null;
        const area = this.layoutAreaFor(wins[0], StageLayout.Tile);
        if (area.width <= 0 || area.height <= 0) return null;
        const cells = [];
        for (const w of wins) {
            const g = w.frameGeometry;
            cells.push({
                x: (g.x - area.x) / area.width,
                y: (g.y - area.y) / area.height,
                w: g.width / area.width,
                h: g.height / area.height,
            });
        }
        const ids = new Set(this.tilingLayouts.map(l => l.id));
        let id = null;
        let name = "";
        for (let n = 1; ; n++) {
            if (!ids.has("custom-" + n)) {
                id = "custom-" + n;
                name = "Custom " + n;
                break;
            }
        }
        const layout = { id: id, name: name, kind: "custom", cells: cells };
        this.tilingLayouts.push(layout);
        this.tilingLayoutId = layout.id;
        this.snapPreview = null;
        st.layoutMode = StageLayout.Tile;
        st.tileLayout = layout.id;
        this.resetStageTiling(st);
        this.scheduleLayout(st);
        this.emit("tiling");
        return layout;
    }

    hasActiveStage(outputName) {
        const st = this.activeStageFor(outputName);
        return !!(st && st.members.length);
    }

    // Whether any stage on this output/desktop/activity holds more than one
    // window. The strip hides its "Tiling layouts" tile when none does.
    hasMultiwindowStage(outputName) {
        const ctx = this.currentCtx(String(outputName));
        for (const [, st] of this.stages) {
            if (st.ctx !== ctx) continue;
            let count = 0;
            for (const id of st.members) {
                if (this.windows.has(id)) count++;
            }
            if (count > 1) return true;
        }
        return false;
    }

    // Active snap highlight for the strip overlay, or null.
    tilingSnap(outputName) {
        const p = this.snapPreview;
        if (!p || p.output !== outputName) return null;
        return {
            windowId: p.windowId,
            cellIndex: p.cellIndex,
            rect: { x: p.rect.x, y: p.rect.y, width: p.rect.width, height: p.rect.height },
        };
    }

    ensureTileAssignments(st, wins, layout, cellCount) {
        const ids = wins.map(w => this.platform.id(w));
        let src = st.tileAssignments;
        let valid = !!src && st.tileLayoutId === layout.id && st.tileCount === ids.length;
        if (valid) {
            const seen = new Set();
            for (const id of ids) {
                const c = src.get(id);
                if (!(c >= 0 && c < cellCount) || seen.has(c)) {
                    valid = false;
                    break;
                }
                seen.add(c);
            }
            if (seen.size !== ids.length) valid = false;
        }
        const clean = new Map();
        if (valid) {
            for (const id of ids) clean.set(id, src.get(id));
        } else {
            for (let i = 0; i < ids.length; i++) clean.set(ids[i], i);
            st.tileCells = null;
        }
        st.tileAssignments = clean;
        st.tileLayoutId = layout.id;
        st.tileCount = ids.length;
        return clean;
    }

    tileRectsFor(st, count, layout, area) {
        const base = tilingLayoutRects(layout, count, area, this.tilingFlushSide());
        if (st && Array.isArray(st.tileCells) && st.tileCells.length === base.length) {
            return st.tileCells.map(c => customCellRect(c, area));
        }
        return base;
    }

    applyTileGeometry(wins, rects, assignment) {
        const prev = this.snapping;
        this.snapping = true;
        try {
            for (let i = 0; i < wins.length; i++) {
                const w = wins[i];
                const cell = assignment.get(this.platform.id(w));
                let r = rects[cell >= 0 && cell < rects.length ? cell : i];
                if (!r) continue;
                if (w.resizeable === false) {
                    const g = w.frameGeometry;
                    r = {
                        x: r.x + Math.max(0, Math.round((r.width - g.width) / 2)),
                        y: r.y + Math.max(0, Math.round((r.height - g.height) / 2)),
                        width: g.width,
                        height: g.height,
                    };
                }
                this.platform.setGeometry(w, r);
            }
        } finally {
            this.snapping = prev;
        }
    }

    applyTileLayout(st, wins) {
        wins = wins || this.layoutWins(st);
        if (!wins.length) return;
        // Remember each window's pre-tile geometry once per tiled session;
        // switching layouts keeps these originals for a later Untile.
        this.capturePreTileGeometry(st, wins);
        const area = this.layoutAreaFor(wins[0], StageLayout.Tile);
        const layout = this.currentTilingLayout(st);
        // Freeze the layout choice on the stage when it first tiles, so later
        // panel picks for another stage do not silently change this one.
        if (!st.tileLayout) st.tileLayout = layout.id;
        const rects = this.tileRectsFor(st, wins.length, layout, area);
        const assignment = this.ensureTileAssignments(st, wins, layout, rects.length);
        this.applyTileGeometry(wins, rects, assignment);
    }

    tiledStageFor(w) {
        if (!w || !this.layoutable(w)) return null;
        const st = this.stageOfWindow(w);
        if (!st) return null;
        if (this.stageLayoutMode(st) !== StageLayout.Tile) return null;
        if (this.active.get(st.ctx) !== st.id) return null;
        return st;
    }

    tilePlan(st) {
        if (!st) return null;
        const wins = this.layoutWins(st);
        if (!wins.length) return null;
        const area = this.layoutAreaFor(wins[0], StageLayout.Tile);
        const layout = this.currentTilingLayout(st);
        const rects = this.tileRectsFor(st, wins.length, layout, area);
        return { wins: wins, area: area, layout: layout, rects: rects };
    }

    updateSnapPreview(w, geometry) {
        const st = this.tiledStageFor(w);
        if (!st) {
            this.snapPreview = null;
            return;
        }
        const plan = this.tilePlan(st);
        const id = this.platform.id(w);
        if (!plan || !plan.wins.some(x => this.platform.id(x) === id)) {
            this.snapPreview = null;
            return;
        }
        const g = geometry || w.frameGeometry;
        const cx = g.x + g.width / 2;
        const cy = g.y + g.height / 2;
        const area = plan.area;
        if (cx < area.x || cx > area.x + area.width || cy < area.y || cy > area.y + area.height) {
            this.snapPreview = null;
            return;
        }
        let best = 0;
        let bestD = Infinity;
        for (let i = 0; i < plan.rects.length; i++) {
            const r = plan.rects[i];
            const dx = Math.max(r.x - cx, 0, cx - (r.x + r.width));
            const dy = Math.max(r.y - cy, 0, cy - (r.y + r.height));
            const d = dx * dx + dy * dy;
            if (d < bestD) {
                bestD = d;
                best = i;
            }
        }
        const out = this.platform.outputName(w);
        const prev = this.snapPreview;
        if (prev && prev.output === out && prev.windowId === id && prev.cellIndex === best) return;
        const r = plan.rects[best];
        this.snapPreview = {
            output: out, windowId: id, cellIndex: best,
            rect: { x: r.x, y: r.y, width: r.width, height: r.height },
        };
    }

    onWindowGeometryChanged(w) {
        if (!this.placing && w) {
            const id = this.platform.id(w);
            if (this.pendingPlacement.has(id)) this.schedulePendingPlacement(w);
        }
        if (!this.snapping && w && w.move && this.tiledStageFor(w)) {
            this.updateSnapPreview(w);
        }
        this.emit("geometry");
    }

    // KWin emits interactiveMoveResizeStepped with the proposed geometry during
    // an interactive move; use it when available so the highlight follows even
    // if frameGeometry lags a frame behind.
    onWindowMoveStepped(w, geometry) {
        if (this.snapping || !w) return;
        this.pendingPlacement.delete(this.platform.id(w));
        if (this.onTiledInteractiveResize(w, geometry)) {
            this.emit("geometry");
            return;
        }
        if (!w.move) return;
        this.updateSnapPreview(w, geometry);
        this.emit("geometry");
    }

    onInteractiveMoveResizeFinished(w) {
        const id = this.platform.id(w);
        this.pendingPlacement.delete(id);
        let resizedTiled = false;
        if (this.config.tileAutoAdjust && this.tileResizeDrag && this.tileResizeDrag.winId === id
            && !(w.move && !w.resize)) {
            resizedTiled = this.applyTileAutoResize(w, w.frameGeometry);
        }
        this.tileResizeDrag = null;
        if (resizedTiled) {
            this.emit("tiling");
            this.emit("geometry");
        }
        if (this.snapPreview && this.snapPreview.windowId === id) {
            const target = this.snapPreview.cellIndex;
            const st = this.tiledStageFor(w);
            this.snapPreview = null;
            if (st) {
                const prev = this.snapping;
                this.snapping = true;
                try {
                    this.snapWindowToCell(st, w, target);
                } finally {
                    this.snapping = prev;
                }
            }
            this.emit("geometry");
        }
        this.scheduleReconcile();
    }

    snapWindowToCell(st, w, cellIndex) {
        const plan = this.tilePlan(st);
        if (!plan) return false;
        const id = this.platform.id(w);
        const ids = plan.wins.map(x => this.platform.id(x));
        if (ids.indexOf(id) < 0) return false;
        if (cellIndex < 0 || cellIndex >= plan.rects.length) return false;
        const assignment = this.ensureTileAssignments(st, plan.wins, plan.layout, plan.rects.length);
        const from = assignment.get(id);
        let other = null;
        for (const [oid, cell] of assignment) {
            if (cell === cellIndex && oid !== id) {
                other = oid;
                break;
            }
        }
        if (other !== null) assignment.set(other, from);
        assignment.set(id, cellIndex);
        st.tileAssignments = assignment;
        this.applyTileGeometry(plan.wins, plan.rects, assignment);
        return true;
    }

    // ----- auto-adjusting tiled windows and gutter dragging -----------------
    // Drag a gutter between tiled windows (or resize one tiled window) and
    // have neighbouring windows adjust so the layout keeps fitting with no
    // overlaps. Disabled by TileAutoAdjust=false.
    isTilingGutterDragging() {
        return !!this.gutterDrag;
    }

    tilingGutters(outputName) {
        if (!this.config.tileAutoAdjust) return [];
        const name = String(outputName || "");
        if (this.gutterDrag) {
            if (this.gutterDrag.output === name)
                return this.gutterDrag.gutters;
            return [];
        }
        const st = this.activeStageFor(name);
        if (!st || this.stageLayoutMode(st) !== StageLayout.Tile) return [];
        const plan = this.tilePlan(st);
        if (!plan || plan.wins.length < 2) return [];
        const rects = plan.wins.map(w => {
            const g = w.frameGeometry;
            return { x: g.x, y: g.y, width: g.width, height: g.height };
        });
        return tilingGuttersFromRects(rects).map(g => ({
            output: name, id: g.id, orientation: g.orientation,
            rect: { x: g.rect.x, y: g.rect.y, width: g.rect.width, height: g.rect.height },
        }));
    }

    beginTilingGutterDrag(outputName, id) {
        if (!this.config.tileAutoAdjust) return false;
        const name = String(outputName || "");
        const st = this.activeStageFor(name);
        if (!st || this.stageLayoutMode(st) !== StageLayout.Tile) return false;
        if (!id) return false;
        const plan = this.tilePlan(st);
        if (!plan || plan.wins.length < 2) return false;
        const rects = plan.wins.map(w => {
            const g = w.frameGeometry;
            return { x: g.x, y: g.y, width: g.width, height: g.height };
        });
        const gs = tilingGuttersFromRects(rects);
        const g = gs.find(x => x.id === id);
        if (!g) return false;
        this.gutterDrag = {
            output: name, stId: st.id, id: id, orientation: g.orientation,
            boundary: g.boundary, pairs: g.pairs.map(p => ({ a: p.a, b: p.b })),
            wins: plan.wins, rects: rects, area: plan.area,
            gutters: gs.map(x => ({
                output: name, id: x.id, orientation: x.orientation,
                rect: { x: x.rect.x, y: x.rect.y, width: x.rect.width, height: x.rect.height },
            })),
        };
        return true;
    }

    applyTileRects(st, wins, rects) {
        const assignment = new Map();
        for (let i = 0; i < wins.length; i++) assignment.set(this.platform.id(wins[i]), i);
        const area = this.layoutAreaFor(wins[0], StageLayout.Tile);
        const cells = new Array(rects.length).fill(null);
        let missing = false;
        for (let i = 0; i < wins.length; i++) {
            const id = this.platform.id(wins[i]);
            const c = st.tileAssignments && st.tileAssignments.has(id) ? st.tileAssignments.get(id) : i;
            if (c < 0 || c >= rects.length) { missing = true; break; }
            cells[c] = {
                x: (rects[i].x - area.x) / Math.max(1, area.width),
                y: (rects[i].y - area.y) / Math.max(1, area.height),
                w: rects[i].width / Math.max(1, area.width),
                h: rects[i].height / Math.max(1, area.height),
            };
        }
        if (missing || cells.some(c => !c)) {
            st.tileCells = rects.map(r => ({
                x: (r.x - area.x) / Math.max(1, area.width),
                y: (r.y - area.y) / Math.max(1, area.height),
                w: r.width / Math.max(1, area.width),
                h: r.height / Math.max(1, area.height),
            }));
        } else {
            st.tileCells = cells;
        }
        this.applyTileGeometry(wins, rects, assignment);
    }

    adjustTilingGutter(outputName, id, delta) {
        const drag = this.gutterDrag;
        if (!drag) return false;
        if (outputName && drag.output !== String(outputName)) return false;
        if (id && drag.id !== id) return false;
        const st = this.stages.get(drag.stId);
        if (!st || this.stages.get(st.id) !== st) return false;
        let minD = -Infinity, maxD = Infinity;
        const rects0 = drag.rects;
        // One window (e.g. Main + stack's main window) can border several
        // neighbours in the same gutter; adjust each window only once.
        const sideA = new Set();
        const sideB = new Set();
        for (const p of drag.pairs) {
            sideA.add(p.a);
            sideB.add(p.b);
        }
        for (const a of sideA) {
            if (drag.orientation === "vertical") {
                minD = Math.max(minD, -(rects0[a].width - TILE_MIN_SIZE));
            } else {
                minD = Math.max(minD, -(rects0[a].height - TILE_MIN_SIZE));
            }
        }
        for (const b of sideB) {
            if (drag.orientation === "vertical") {
                maxD = Math.min(maxD, rects0[b].width - TILE_MIN_SIZE);
            } else {
                maxD = Math.min(maxD, rects0[b].height - TILE_MIN_SIZE);
            }
        }
        let d = Number(delta);
        if (!isFinite(d)) d = 0;
        d = Math.max(minD, Math.min(maxD, d));
        d = Math.round(d);
        const rects = rects0.map(r => ({ x: r.x, y: r.y, width: r.width, height: r.height }));
        for (const a of sideA) {
            if (drag.orientation === "vertical") rects[a].width += d;
            else rects[a].height += d;
        }
        for (const b of sideB) {
            if (drag.orientation === "vertical") {
                rects[b].x += d;
                rects[b].width -= d;
            } else {
                rects[b].y += d;
                rects[b].height -= d;
            }
        }
        this.applyTileRects(st, drag.wins, rects);
        return true;
    }

    endTilingGutterDrag(outputName) {
        const drag = this.gutterDrag;
        if (!drag) return false;
        if (outputName && drag.output !== String(outputName)) return false;
        this.gutterDrag = null;
        this.emit("tiling");
        return true;
    }

    beginTileResizeDrag(w) {
        if (!this.config.tileAutoAdjust) return null;
        const id = this.platform.id(w);
        if (this.tileResizeDrag && this.tileResizeDrag.winId === id) return this.tileResizeDrag;
        const st = this.tiledStageFor(w);
        if (!st) return null;
        const plan = this.tilePlan(st);
        if (!plan || plan.wins.length < 2) return null;
        const wins = plan.wins;
        const idx = wins.map(x => this.platform.id(x)).indexOf(id);
        if (idx < 0) return null;
        const rects = wins.map(x => {
            const g = x.frameGeometry;
            return { x: g.x, y: g.y, width: g.width, height: g.height };
        });
        this.tileResizeDrag = {
            stId: st.id, winId: id, winIndex: idx, area: plan.area,
            wins: wins, rects: rects,
        };
        return this.tileResizeDrag;
    }

    applyTileAutoResize(w, geometry) {
        const id = this.platform.id(w);
        let drag = this.tileResizeDrag;
        if (drag && drag.winId !== id) drag = null;
        if (!drag) drag = this.beginTileResizeDrag(w);
        if (!drag) return false;
        const st = this.stages.get(drag.stId);
        if (!st || this.active.get(st.ctx) !== st.id) return false;
        const origRects = drag.rects;
        const idx = drag.winIndex;
        const orig = origRects[idx];
        const g = geometry || w.frameGeometry;
        const origRight = orig.x + orig.width;
        const origBottom = orig.y + orig.height;
        const gRight = g.x + g.width;
        const gBottom = g.y + g.height;
        let dL = g.x - orig.x;
        let dR = gRight - origRight;
        let dT = g.y - orig.y;
        let dB = gBottom - origBottom;
        if (Math.abs(dL) < 0.5) dL = 0;
        if (Math.abs(dR) < 0.5) dR = 0;
        if (Math.abs(dT) < 0.5) dT = 0;
        if (Math.abs(dB) < 0.5) dB = 0;
        const rightP = [], leftP = [], bottomP = [], topP = [];
        for (let j = 0; j < origRects.length; j++) {
            if (j === idx) continue;
            const r = origRects[j];
            const vOverlap = Math.min(origBottom, r.y + r.height) - Math.max(orig.y, r.y);
            const hOverlap = Math.min(origRight, r.x + r.width) - Math.max(orig.x, r.x);
            if (vOverlap > 0.5) {
                const gapR = r.x - origRight;
                if (gapR >= -0.5 && gapR <= TILE_GAP + 4) rightP.push(j);
                const gapL = orig.x - (r.x + r.width);
                if (gapL >= -0.5 && gapL <= TILE_GAP + 4) leftP.push(j);
            }
            if (hOverlap > 0.5) {
                const gapB = r.y - origBottom;
                if (gapB >= -0.5 && gapB <= TILE_GAP + 4) bottomP.push(j);
                const gapT = orig.y - (r.y + r.height);
                if (gapT >= -0.5 && gapT <= TILE_GAP + 4) topP.push(j);
            }
        }
        if (rightP.length) {
            let max = Infinity;
            for (const j of rightP) max = Math.min(max, origRects[j].width - TILE_MIN_SIZE);
            dR = Math.min(dR, max);
        }
        if (leftP.length) {
            let min = -Infinity;
            for (const j of leftP) min = Math.max(min, -(origRects[j].width - TILE_MIN_SIZE));
            dL = Math.max(dL, min);
        }
        if (bottomP.length) {
            let max = Infinity;
            for (const j of bottomP) max = Math.min(max, origRects[j].height - TILE_MIN_SIZE);
            dB = Math.min(dB, max);
        }
        if (topP.length) {
            let min = -Infinity;
            for (const j of topP) min = Math.max(min, -(origRects[j].height - TILE_MIN_SIZE));
            dT = Math.max(dT, min);
        }
        const rects = origRects.map(r => ({ x: r.x, y: r.y, width: r.width, height: r.height }));
        rects[idx] = {
            x: orig.x + dL, y: orig.y + dT,
            width: orig.width + dR - dL, height: orig.height + dB - dT,
        };
        for (const j of rightP) { rects[j].x += dR; rects[j].width -= dR; }
        for (const j of leftP) { rects[j].width += dL; }
        for (const j of bottomP) { rects[j].y += dB; rects[j].height -= dB; }
        for (const j of topP) { rects[j].height += dT; }
        this.applyTileRects(st, drag.wins, rects);
        return true;
    }

    onInteractiveMoveResizeStarted(w) {
        const id = this.platform.id(w);
        this.pendingPlacement.delete(id);
        if (!this.config.tileAutoAdjust) return;
        this.tileResizeDrag = null;
        if (w && w.resize && this.tiledStageFor(w)) this.beginTileResizeDrag(w);
    }

    onTiledInteractiveResize(w, geometry) {
        if (!this.config.tileAutoAdjust || !w) return false;
        if (w.move && !w.resize) {
            this.tileResizeDrag = null;
            return false;
        }
        let drag = this.tileResizeDrag && this.tileResizeDrag.winId === this.platform.id(w)
            ? this.tileResizeDrag : null;
        if (!drag) {
            const st = this.tiledStageFor(w);
            if (!st) return false;
            const plan = this.tilePlan(st);
            if (!plan || plan.wins.length < 2) return false;
            const idx = plan.wins.map(x => this.platform.id(x)).indexOf(this.platform.id(w));
            if (idx < 0) return false;
            const orig = plan.wins[idx].frameGeometry;
            const g = geometry || w.frameGeometry;
            const resized = w.resize
                || Math.abs(g.width - orig.width) > 0.5 || Math.abs(g.height - orig.height) > 0.5;
            if (!resized) return false;
            drag = this.beginTileResizeDrag(w);
            if (!drag) return false;
        }
        return this.applyTileAutoResize(w, geometry || w.frameGeometry);
    }

    // Cascade only places windows that have no cascade slot in this stage yet.
    // Existing windows keep their geometry across switches and membership
    // changes. The first window sits in the centre; each newly opened or moved
    // window is centred on its own size, offset by one more step, and raised in
    // front of the stack. Width and height are always preserved.
    cascadeRectFor(w, slot) {
        const g = w.frameGeometry;
        const area = this.layoutAreaFor(w, StageLayout.Cascade);
        let width = g.width;
        if (width > area.width && w.resizeable) width = area.width;
        const maxX = Math.max(0, area.width - width);
        const maxY = Math.max(0, area.height - g.height);
        const centredX = Math.round((area.width - width) / 2);
        const centredY = Math.round((area.height - g.height) / 2);
        let relX = Math.max(0, Math.min(maxX, centredX + slot * CASCADE_STEP));
        if (width > area.width && this.config.stripVisible && this.config.keepClear
            && this.config.stripOnRight) {
            // Fixed-size window wider than the area: align its right edge
            // with the strip-free area instead of covering the strip.
            relX = area.width - width;
        }
        return {
            x: area.x + relX,
            y: area.y + Math.max(0, Math.min(maxY, centredY + slot * CASCADE_STEP)),
            width: width,
            height: g.height,
        };
    }

    applyCascadeLayout(st) {
        // Oldest first: the newest/most recently moved window lands last and is
        // raised last, so it ends up in front of the earlier ones.
        for (let i = st.members.length - 1; i >= 0; i--) {
            const id = st.members[i];
            const w = this.windows.get(id);
            if (!this.layoutable(w)) continue;
            if (st.cascadeSlots.has(id)) continue;
            const slot = st.cascadeNext++;
            st.cascadeSlots.set(id, slot);
            this.platform.setGeometry(w, this.cascadeRectFor(w, slot));
            this.platform.raise(w);
        }
    }

    // ----- keeping windows clear of the strip -------------------------------
    setStripVisible(v) {
        this.config.stripVisible = !!v;
        if (v) {
            for (const [, sid] of this.active) {
                const st = this.stages.get(sid);
                if (st) for (const m of st.members) this.scheduleClearance(this.windows.get(m));
            }
        } else {
            for (const id of this.adjusted) {
                const w = this.windows.get(id);
                if (w) this.platform.remaximize(w);
            }
            this.adjusted.clear();
        }
        for (const [, st] of this.stages) {
            if (this.stageLayoutMode(st) === StageLayout.Keep) continue;
            st.layoutDirty = true;
            if (this.active.get(st.ctx) === st.id) this.scheduleLayout(st);
        }
        this.emit("strip");
    }

    scheduleClearance(w) {
        if (!w) return;
        this.platform.defer(() => this.applyClearance(w));
    }

    // Rectangle to move a window to, or null to leave it alone. Pure apart from
    // reading the window.
    clearanceFor(w, area) {
        if (!this.config.stripVisible || !this.config.keepClear) return null;
        if (w.fullScreen || w.minimized || this.hider.isHidden(w)) return null;
        const g = w.frameGeometry;
        const areaRight = area.x + area.width;
        // Quick-tiled windows (`tile` is set in KWin 6) count as edge-attached,
        // like maximized ones. For those the Shrink/Offset policies reserve the
        // whole strip column so the dropdown makes a real difference; ordinary
        // windows only keep the narrow edge reserve.
        const edgeAttached = (w.maximizeMode & MAXIMIZE_HORIZONTAL) !== 0 || !!w.tile;
        const wantedReserve = edgeAttached ? this.config.stripWidth : STRIP_WORKAREA_RESERVE;
        const reserve = Math.min(wantedReserve, Math.max(0, area.width - 1));
        if (this.config.stripOnRight) {
            const boundary = areaRight - reserve;
            if (g.x + g.width <= boundary + 0.5) return null;
            if (edgeAttached) {
                if (this.config.clearancePolicy === ClearancePolicy.Off) return null;
                if (this.config.clearancePolicy === ClearancePolicy.Offset) {
                    return { x: boundary - g.width, y: g.y, width: g.width, height: g.height, maximized: true };
                }
                return { x: g.x, y: g.y, width: Math.max(1, boundary - g.x), height: g.height, maximized: true };
            }
            if (!w.moveable) return null;
            let width = g.width;
            let x = boundary - width;
            if (x < area.x && w.resizeable) {
                width = Math.max(1, boundary - area.x);
                x = area.x;
            }
            return { x: x, y: g.y, width: width, height: g.height, maximized: false };
        }
        const left = area.x + reserve;
        if (g.x >= left - 0.5) return null;
        if (edgeAttached) {
            if (this.config.clearancePolicy === ClearancePolicy.Off) return null;
            if (this.config.clearancePolicy === ClearancePolicy.Offset) {
                return { x: left, y: g.y, width: g.width, height: g.height, maximized: true };
            }
            return { x: left, y: g.y, width: Math.max(1, g.x + g.width - left), height: g.height, maximized: true };
        }
        if (!w.moveable) return null;
        let width = g.width;
        if (left + width > areaRight && w.resizeable) width = Math.max(1, areaRight - left);
        return { x: left, y: g.y, width: width, height: g.height, maximized: false };
    }

    applyClearance(w) {
        const id = this.platform.id(w);
        if (!this.windows.has(id) || !this.windowStage.has(id)) return;
        const st = this.stageOfWindow(w);
        if (!st || this.active.get(st.ctx) !== st.id) return;
        const r = this.clearanceFor(w, this.platform.maximizeArea(w));
        if (!r) return;
        this.platform.setGeometry(w, r);
        if (r.maximized) this.adjusted.add(id);
    }
}

// ---------------------------------------------------------------------------
// KWin adapter. main.qml passes in the QML globals, because an ES module cannot
// see Workspace/KWin/Qt on its own:
//
//   env = { workspace: Workspace, kwin: KWin, rect: Qt.rect, defer: Qt.callLater, log }
// ---------------------------------------------------------------------------
export function createKWinPlatform(env) {
    const ws = env.workspace;
    const KW = env.kwin;
    const toArray = list => {
        const out = [];
        if (!list) return out;
        for (let i = 0; i < list.length; i++) out.push(list[i]);
        return out;
    };
    const p = {
        id(w) {
            // internalId is a QUuid; String() yields "{xxxxxxxx-...}".
            return String(w.internalId);
        },
        // Declarative scripts expose Workspace.windows (a QQmlListProperty).
        // windowList() exists only on the imperative JS workspace wrapper.
        windows() {
            if (ws.windows !== undefined) return toArray(ws.windows);
            return toArray(ws.windowList());
        },
        stackingOrder() {
            return toArray(ws.stackingOrder);
        },
        activeWindow() {
            return ws.activeWindow;
        },
        activate(w) {
            ws.activeWindow = w;
        },
        raise(w) {
            ws.raiseWindow(w);
        },
        isOwnWindow(w) {
            return w.caption === STRIP_TITLE || w.caption === GUTTER_TITLE;
        },
        outputName(w) {
            return w.output ? String(w.output.name) : "";
        },
        desktopsOf(w) {
            return toArray(w.desktops);
        },
        // null = on all desktops (or none): those windows are left alone.
        desktopIdOf(w) {
            if (w.onAllDesktops) return null;
            const d = toArray(w.desktops);
            if (d.length !== 1) return null;
            const hidden = p.findHiddenDesktop();
            if (hidden && d[0] === hidden) return null;
            return String(d[0].id);
        },
        currentDesktop() {
            return ws.currentDesktop;
        },
        // KWin 6 can track a current desktop per output, but by default all
        // outputs share the global one, which is what we use.
        currentDesktopId() {
            return ws.currentDesktop ? String(ws.currentDesktop.id) : "";
        },
        // KWin exposes the current activity ID as a string; older/fake
        // workspaces may not have activities at all.
        currentActivityId() {
            const a = ws.currentActivity;
            return a !== undefined && a !== null ? String(a) : "";
        },
        // null = on all activities (left alone like windows on all desktops);
        // "" = workspace does not report activities (tests / old KWin).
        activityIdOf(w) {
            if (w.activities === undefined) return "";
            const a = toArray(w.activities);
            if (a.length !== 1) return null;
            return String(a[0]);
        },
        transientsOf(w) {
            return p.windows().filter(t => t !== w && t.transient && rootOf(t) === w);
        },
        findHiddenDesktop() {
            return toArray(ws.desktops).find(d => d.name === HIDDEN_DESKTOP_NAME) || null;
        },
        ensureHiddenDesktop() {
            let d = p.findHiddenDesktop();
            if (d) return d;
            // createDesktop() returns void in the scripting API, so look the
            // desktop up by name afterwards.
            ws.createDesktop(ws.desktops.length, HIDDEN_DESKTOP_NAME);
            d = p.findHiddenDesktop();
            if (!d) env.log("could not create hidden desktop");
            return d;
        },
        removeHiddenDesktop() {
            const d = p.findHiddenDesktop();
            if (d) ws.removeDesktop(d);
        },
        maximizeArea(w) {
            return ws.clientArea(KW.MaximizeArea, w);
        },
        setGeometry(w, r) {
            // On a maximized window this changes the geometry while
            // maximizeMode stays MaximizeFull (KWin 6 keeps it until the next
            // work-area change, which is why maximizedChanged re-applies it).
            w.frameGeometry = env.rect(r.x, r.y, r.width, r.height);
        },
        remaximize(w) {
            if (w.maximizeMode === 3) {
                w.setMaximize(false, false);
                w.setMaximize(true, true);
            }
        },
        defer(fn) {
            env.defer(fn);
        },
        deferDelay(fn, ms) {
            if (env.deferDelay) env.deferDelay(fn, ms);
            else env.defer(fn);
        },
        log(msg) {
            env.log("[kstage] " + msg);
        },
    };
    return p;
}

// Wire KWin's workspace signals to a StageManager. Returns a disconnect function.
export function attachToWorkspace(sm, ws) {
    let lastDesktop = ws.currentDesktop;
    const handlers = [
        [ws.windowAdded, w => {
            // Menus and popups count right away; everything else waits a tick
            // so KWin has finished setting the window up.
            sm.trackAbove(w);
            sm.platform.defer(() => {
                if (!w.deleted) sm.onWindowAdded(w);
            });
        }],
        [ws.windowRemoved, w => sm.onWindowRemoved(w)],
        [ws.windowActivated, w => sm.onWindowActivated(w)],
        [ws.currentDesktopChanged, () => {
            // Never let anyone navigate onto the hidden desktop.
            const hidden = sm.hider.kind === Strategy.HiddenDesktop ? sm.platform.findHiddenDesktop() : null;
            if (hidden && ws.currentDesktop === hidden && lastDesktop && lastDesktop !== hidden) {
                ws.currentDesktop = lastDesktop;
                return;
            }
            lastDesktop = ws.currentDesktop;
            sm.onCurrentDesktopChanged();
        }],
        [ws.currentActivityChanged, () => sm.onCurrentDesktopChanged()],
        [ws.screensChanged, () => sm.onScreensChanged()],
    ];
    for (const [sig, fn] of handlers) connectSignal(sig, fn);
    return () => {
        for (const [sig, fn] of handlers) disconnectSignal(sig, fn);
    };
}
