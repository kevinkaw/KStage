// SPDX-License-Identifier: MIT
//
// Minimal stand-ins for the KWin objects the core logic touches, so the state
// machine can be exercised without a running compositor.

export class Signal {
    constructor() {
        this.handlers = [];
    }
    connect(fn) {
        this.handlers.push(fn);
    }
    disconnect(fn) {
        this.handlers = this.handlers.filter(h => h !== fn);
    }
    emit(...args) {
        for (const h of this.handlers.slice()) h(...args);
    }
}

let nextId = 1;
let nextDesktopId = 100;

function originFor(output) {
    return output && output.geometry ? output.geometry : { x: 0, y: 0, width: 1920, height: 1080 };
}

export class FakeWindow {
    constructor(ws, opts) {
        opts = opts || {};
        this.ws = ws;
        this.internalId = "{fake-window-" + nextId++ + "}";
        this.resourceClass = opts.cls || "app";
        this.caption = opts.caption || this.resourceClass;
        this.captionNormal = this.caption;
        this.icon = opts.icon || "application-x-executable";
        this.normalWindow = opts.normalWindow !== false;
        this.desktopWindow = !!opts.desktopWindow;
        // Left undefined unless the test opts in, so platform.activityIdOf
        // reports "no activity info" and ctx stays output|desktop.
        this.activities = opts.activities;
        this.specialWindow = !!opts.specialWindow;
        this.skipTaskbar = !!opts.skipTaskbar;
        this.managed = opts.managed !== false;
        this.deleted = false;
        this.transient = !!opts.transientFor;
        this.transientFor = opts.transientFor || null;
        this.output = opts.output || ws.screens[0];
        this._desktops = (opts.desktops || [opts.desktop || ws.currentDesktop]).slice();
        this.onAllDesktops = !!opts.onAllDesktops;
        this._minimized = !!opts.minimized;
        this.maximizeMode = opts.maximizeMode || 0;
        this.fullScreen = !!opts.fullScreen;
        this.moveable = opts.moveable !== false;
        this.resizeable = opts.resizeable !== false;
        this.maximizable = opts.maximizable !== false;
        this.keepAbove = !!opts.keepAbove;
        this.move = false;
        this.resize = false;
        this.tile = opts.tile || null;
        this.hidden = false;
        this.appletPopup = !!opts.appletPopup;
        this.popupWindow = !!opts.popupWindow;
        this.tooltip = !!opts.tooltip;
        this.notification = !!opts.notification;
        this.onScreenDisplay = !!opts.onScreenDisplay;
        this._frameGeometry = opts.geometry || { x: 400, y: 100, width: 800, height: 600 };
        this.minimizeHistory = [];
        this.maximizeHistory = [];
        for (const s of ["outputChanged", "desktopsChanged", "skipTaskbarChanged", "interactiveMoveResizeStarted",
            "interactiveMoveResizeFinished", "interactiveMoveResizeStepped", "minimizedChanged", "maximizedChanged",
            "fullScreenChanged", "frameGeometryChanged"])
            this[s] = new Signal();
    }

    get frameGeometry() {
        return this._frameGeometry;
    }
    set frameGeometry(g) {
        this._frameGeometry = g;
        this.frameGeometryChanged.emit();
    }

    get minimized() {
        return this._minimized;
    }
    set minimized(v) {
        if (v === this._minimized) return;
        this._minimized = v;
        this.minimizeHistory.push(v);
        this.minimizedChanged.emit();
        // KWin moves focus away from a window that gets minimized.
        if (v && this.ws.activeWindow === this) this.ws.setActive(null);
    }

    get desktops() {
        return this._desktops;
    }
    set desktops(v) {
        this._desktops = v.slice();
        this.desktopsChanged.emit();
    }

    setMaximize(h, v) {
        this.maximizeMode = (h ? 2 : 0) | (v ? 1 : 0);
        this.maximizeHistory.push([h, v]);
        this.maximizedChanged.emit();
    }
}

export class FakeWorkspace {
    constructor() {
        this.screens = [
            { name: "DP-1", geometry: { x: 0, y: 0, width: 1920, height: 1080 } },
            { name: "DP-2", geometry: { x: 1920, y: 0, width: 1920, height: 1080 } },
        ];
        this.desktops = [
            { id: "d1", name: "Desktop 1" },
            { id: "d2", name: "Desktop 2" },
        ];
        this.currentDesktop = this.desktops[0];
        this.currentActivity = null;
        this.windows = [];
        this.stackingOrder = [];
        this._active = null;
        this.windowAdded = new Signal();
        this.windowRemoved = new Signal();
        this.windowActivated = new Signal();
        this.currentDesktopChanged = new Signal();
        this.currentActivityChanged = new Signal();
        this.screensChanged = new Signal();
        this.raised = [];
        this.createdDesktops = [];
        this.removedDesktops = [];
    }

    get activeWindow() {
        return this._active;
    }
    set activeWindow(w) {
        this.setActive(w);
    }
    setActive(w) {
        if (this._active === w) return;
        this._active = w;
        this.windowActivated.emit(w);
    }
    raiseWindow(w) {
        this.raised.push(w);
        this.stackingOrder = this.stackingOrder.filter(x => x !== w).concat([w]);
    }
    createDesktop(pos, name) {
        const d = { id: "dc-" + nextDesktopId++, name: name };
        this.desktops.splice(Math.min(pos, this.desktops.length), 0, d);
        this.createdDesktops.push(d);
        return d;
    }
    removeDesktop(d) {
        this.desktops = this.desktops.filter(x => x !== d);
        this.removedDesktops.push(d);
    }
    clientArea(_opt, thing) {
        const out = thing && thing.output ? thing.output : thing;
        const g = originFor(out);
        return { x: g.x, y: g.y, width: g.width, height: g.height };
    }

    // --- test helpers ------------------------------------------------------
    open(opts) {
        const w = new FakeWindow(this, opts);
        this.windows.push(w);
        this.stackingOrder.push(w);
        return w;
    }
    // Simulates a window being mapped: windowAdded fires, then (unless it is
    // minimized, transient or special) KWin focuses it.
    add(opts) {
        const w = this.open(opts);
        this.windowAdded.emit(w);
        if (!w.minimized && !w.transient && !opts.desktopWindow) this.setActive(w);
        return w;
    }
    close(w) {
        this.windows = this.windows.filter(x => x !== w);
        this.stackingOrder = this.stackingOrder.filter(x => x !== w);
        w.deleted = true;
        this.windowRemoved.emit(w);
        if (this._active === w) this.setActive(null);
        return w;
    }
}

// A deferred-call queue drained by hand, standing in for Qt.callLater.
export function makeEnv(ws) {
    const queue = [];
    const env = {
        workspace: ws,
        kwin: { MaximizeArea: 2 },
        rect: (x, y, width, height) => ({ x: x, y: y, width: width, height: height }),
        defer: fn => queue.push(fn),
        log: () => {},
        flush(maxBatches) {
            const limit = maxBatches === undefined ? 100 : maxBatches;
            for (let i = 0; i < limit && queue.length; i++) {
                const batch = queue.splice(0);
                for (const fn of batch) fn();
            }
        },
    };
    return env;
}
