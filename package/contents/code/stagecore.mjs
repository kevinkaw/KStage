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

export const VERSION = "1.3.0";
export const Strategy = Object.freeze({ Minimize: "minimize", HiddenDesktop: "desktop" });
export const ClearancePolicy = Object.freeze({ Shrink: 0, Offset: 1, Off: 2 });

// Internal QML windows created by scripts are reported as normal windows with
// an empty resourceClass, so the title is the only reliable way to spot ours.
export const STRIP_TITLE = "KStage Strip";
export const HIDDEN_DESKTOP_NAME = "KStage (hidden)";

// KWin::MaximizeMode bit: MaximizeHorizontal. Together with MaximizeVertical it
// forms MaximizeFull (3), which is what `maximizeMode` reads.
const MAXIMIZE_HORIZONTAL = 2;

export function defaultConfig() {
    return {
        stripWidth: 180,
        maxStages: 6,
        strategy: Strategy.Minimize,
        autoSwitch: true,
        // Default: maximized/tiled windows take the full screen and overlap
        // the strip, which then slides away and peeks back on hover.
        clearancePolicy: ClearancePolicy.Off,
        keepClear: true,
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
    return {
        stripWidth: Math.max(80, toInt(raw.StripWidth, d.stripWidth)),
        maxStages: Math.max(1, toInt(raw.MaxVisibleStages, d.maxStages)),
        strategy: toInt(raw.HidingStrategy, 0) === 1 ? Strategy.HiddenDesktop : Strategy.Minimize,
        autoSwitch: toBool(raw.AutoSwitchOnFocus, d.autoSwitch),
        clearancePolicy: Math.min(2, Math.max(0, toInt(raw.MaximizedPolicy, d.clearancePolicy))),
        keepClear: toBool(raw.KeepWindowsClear, d.keepClear),
        groupByClass: toBool(raw.GroupByClass, d.groupByClass),
        floatFixedSize: toBool(raw.FloatFixedSizeWindows, d.floatFixedSize),
        persistGroups: toBool(raw.PersistGroups, d.persistGroups),
        stripVisible: toBool(raw.ShowStripOnStart, d.stripVisible),
        stripOnRight: toInt(raw.StripPosition, 0) === 1,
        tileRotation: Math.min(60, Math.max(0, toInt(raw.TileRotation, d.tileRotation))),
        tileShadow: Math.min(100, Math.max(0, toInt(raw.TileShadow, d.tileShadow))),
        compactCountLabel: toInt(raw.WindowCountStyle, 0) === 1,
        newWindowPolicy: toInt(raw.NewWindowPolicy, d.newWindowPolicy) === 0 ? 0 : 1,
    };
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
    constructor(platform, config, persisted) {
        this.platform = platform;
        this.config = Object.assign(defaultConfig(), config || {});
        this.hider = createHider(this.config.strategy, platform);

        this.stages = new Map();
        this.windowStage = new Map(); // managed window id -> stage id
        this.windows = new Map(); // id -> window, every managed window
        this.active = new Map(); // ctx -> stage id
        this.affinity = new Map(); // resourceClass -> group token
        this.adjusted = new Set(); // ids of maximized windows we moved for the strip
        this.stashed = new Set(); // ctxs whose stages were all sent to the strip
        this.above = new Map(); // id -> window the strip must stay clear of
        this.connections = new Map(); // id -> [[signal, handler], ...]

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
            [w.interactiveMoveResizeFinished, reconcile],
            [w.frameGeometryChanged, () => this.emit("geometry")],
            [w.minimizedChanged, () => this.onMinimizedChanged(w)],
            [w.maximizedChanged, () => this.scheduleClearance(w)],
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
        this.hider.forget(w);
    }

    // Place a managed window in a stage: the stage its app class was grouped
    // into, the currently shown stage when the new-window policy asks for it,
    // or a fresh stage of its own.
    adopt(w, joinCurrent) {
        const id = this.platform.id(w);
        if (!this.windows.has(id)) return null; // not tracked (floating)
        if (this.windowStage.has(id)) return this.stages.get(this.windowStage.get(id));
        const ctx = this.effectiveCtx(w);
        if (ctx === null) return null; // on all desktops, or no output yet
        let st = null;
        if (this.config.groupByClass) {
            const token = this.affinity.get(w.resourceClass);
            if (token !== undefined) st = this.findStageByToken(ctx, token, id);
            // Similar windows are grouped: a second Dolphin window joins the
            // stage that already holds a Dolphin window.
            if (!st) st = this.findStageByClass(ctx, w.resourceClass, id);
        }
        let joinedCurrent = false;
        if (!st && joinCurrent) {
            const active = this.stages.get(this.active.get(ctx));
            if (active && active.ctx === ctx) {
                st = active;
                joinedCurrent = true;
            }
        }
        if (!st) st = this.newStage(ctx);
        st.members.unshift(id);
        this.windowStage.set(id, st.id);
        if (joinedCurrent) this.unifyAffinity(st);
        return st;
    }

    newStage(ctx) {
        const st = { id: this.nextStageId++, ctx: ctx, members: [], lastUsed: ++this.clock };
        this.stages.set(st.id, st);
        return st;
    }

    deleteStage(st) {
        this.stages.delete(st.id);
        if (this.active.get(st.ctx) === st.id) this.active.delete(st.ctx);
    }

    removeMember(st, id) {
        const i = st.members.indexOf(id);
        if (i >= 0) st.members.splice(i, 1);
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
        this.removeMember(from, id);
        to.members.unshift(id);
        this.windowStage.set(id, to.id);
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
        const joinCurrent = this.config.newWindowPolicy === 1 && !w.minimized;
        const st = this.adopt(w, joinCurrent);
        if (!st) return;
        if (st.members.length > 1) this.platform.log("new window joined stage " + st.id);
        if (w.minimized) {
            // Started minimized: file it under its stage, leave it alone.
            this.emit("added");
            return;
        }
        this.switchTo(st.id, { focus: w });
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
        // like maximized ones.
        const edgeAttached = (w.maximizeMode & MAXIMIZE_HORIZONTAL) !== 0 || !!w.tile;
        if (this.config.stripOnRight) {
            const boundary = areaRight - this.config.stripWidth;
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
        const left = area.x + this.config.stripWidth;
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
            return w.caption === STRIP_TITLE;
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
