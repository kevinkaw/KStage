// SPDX-License-Identifier: MIT
//
// Unit tests for the Stage Manager core, run with the Qt QML runtime:
//
//   QT_QPA_PLATFORM=offscreen qml6 tests/run-tests.qml
//
// A tiny harness is used instead of qmltestrunner because the latter refuses
// relative ES module imports without a version in Qt 6.12.

import QtQml
import "../package/contents/code/stagecore.mjs" as Core
import "fakes.mjs" as F

QtObject {
    id: runner

    property int passed: 0
    property int failed: 0
    property string current: ""
    readonly property string ctx1: "DP-1|d1"

    function check(cond, msg) {
        if (cond) {
            runner.passed++;
            return true;
        }
        runner.failed++;
        console.log("  FAIL [" + runner.current + "] " + msg);
        return false;
    }

    function eq(actual, expected, msg) {
        if (actual === expected) {
            runner.passed++;
            return true;
        }
        runner.failed++;
        console.log("  FAIL [" + runner.current + "] " + msg + " — got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected));
        return false;
    }

    function geomIs(g, x, y, w, h, msg) {
        const ok = !!g && Math.abs(g.x - x) < 0.001 && Math.abs(g.y - y) < 0.001
            && Math.abs(g.width - w) < 0.001 && Math.abs(g.height - h) < 0.001;
        if (ok) {
            runner.passed++;
            return true;
        }
        runner.failed++;
        console.log("  FAIL [" + runner.current + "] " + msg + " — got " + JSON.stringify(g));
        return false;
    }

    function makeRig(rawConfig, persisted) {
        const ws = new F.FakeWorkspace();
        const env = F.makeEnv(ws);
        const platform = Core.createKWinPlatform(env);
        const sm = new Core.StageManager(platform, Core.normalizeConfig(rawConfig || {}), persisted || null);
        const detach = Core.attachToWorkspace(sm, ws);
        return {
            ws: ws,
            env: env,
            sm: sm,
            detach: detach,
            flush: env.flush,
            close: function () {
                detach();
                sm.shutdown();
                env.flush();
            },
        };
    }

    // -----------------------------------------------------------------------
    // Tests
    // -----------------------------------------------------------------------

    function t_config() {
        const d = Core.normalizeConfig({});
        eq(d.stripWidth, 180, "default strip width");
        eq(d.maxStages, 6, "default max stages");
        eq(d.strategy, "minimize", "default hiding strategy");
        eq(d.autoSwitch, true, "default autoSwitch");
        eq(d.clearancePolicy, 0, "default clearance policy");
        eq(d.keepClear, true, "default keepClear");
        eq(d.groupByClass, true, "default groupByClass");
        eq(d.floatFixedSize, true, "default floatFixedSize");
        eq(d.persistGroups, false, "default persistGroups");
        eq(d.stripVisible, true, "default stripVisible");

        const c = Core.normalizeConfig({
            StripWidth: "240", MaxVisibleStages: "3", HidingStrategy: "1", AutoSwitchOnFocus: "false",
            MaximizedPolicy: "2", KeepWindowsClear: "true", GroupByClass: 0,
            FloatFixedSizeWindows: "false", PersistGroups: true, ShowStripOnStart: "false",
        });
        eq(c.stripWidth, 240, "string int parsed");
        eq(c.maxStages, 3, "string maxStages parsed");
        eq(c.strategy, "desktop", "strategy 1 is hidden desktop");
        eq(c.autoSwitch, false, "string false parsed");
        eq(c.clearancePolicy, 2, "policy parsed");
        eq(c.keepClear, true, "keepClear true");
        eq(c.groupByClass, false, "numeric 0 is false");
        eq(c.floatFixedSize, false, "string false floatFixedSize");
        eq(c.persistGroups, true, "bool persistGroups");
        eq(c.stripVisible, false, "string false stripVisible");

        eq(Core.normalizeConfig({ StripWidth: 10 }).stripWidth, 80, "strip width clamped at minimum");
        eq(Core.normalizeConfig({ MaxVisibleStages: 0 }).maxStages, 1, "max stages clamped at minimum");
        eq(Core.normalizeConfig({ MaximizedPolicy: 9 }).clearancePolicy, 2, "policy clamped at maximum");
        eq(Core.normalizeConfig({ StripWidth: "abc" }).stripWidth, 180, "invalid int falls back to default");
    }

    function t_classify() {
        const ws = new F.FakeWorkspace();
        const p = Core.createKWinPlatform(F.makeEnv(ws));
        const normal = ws.open({ cls: "kate" });
        eq(Core.classify(normal, p), "manage", "normal window is managed");
        const parent = ws.open({ cls: "kate" });
        const dialog = ws.open({ cls: "kate", transientFor: parent, normalWindow: false });
        eq(Core.classify(dialog, p), "transient", "dialog is transient");
        eq(Core.rootOf(dialog), parent, "root of dialog is parent");
        eq(Core.classify(ws.open({ skipTaskbar: true }), p), "ignore", "skip-taskbar ignored");
        eq(Core.classify(ws.open({ normalWindow: false }), p), "ignore", "non-normal ignored");
        eq(Core.classify(ws.open({ specialWindow: true }), p), "ignore", "special ignored");
        eq(Core.classify(ws.open({ managed: false }), p), "ignore", "unmanaged ignored");
        eq(Core.classify(ws.open({ caption: Core.STRIP_TITLE }), p), "ignore", "our strip ignored");
        const deleted = ws.open({});
        deleted.deleted = true;
        eq(Core.classify(deleted, p), "ignore", "deleted ignored");
        eq(Core.classify(null, p), "ignore", "null ignored");

        check(Core.isFloating(ws.open({ resizeable: false, maximizable: false })), "fixed-size window is floating");
        check(Core.isFloating(ws.open({ keepAbove: true })), "keep-above window is floating");
        check(!Core.isFloating(normal), "normal window is not floating");

        const popup = ws.open({ normalWindow: false, appletPopup: true });
        check(Core.isPopupLike(popup, p), "applet popup is popup-like");
        check(Core.isPopupLike(ws.open({ tooltip: true }), p), "tooltip is popup-like");
        check(Core.isPopupLike(ws.open({ notification: true }), p), "notification is popup-like");
        check(!Core.isPopupLike(normal, p), "normal window is not popup-like");
        check(!Core.isPopupLike(ws.open({ desktopWindow: true }), p), "desktop window is not popup-like");
    }

    function t_empty_start() {
        const r = makeRig();
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 0, "no windows, no stages");
        eq(r.sm.stripStages("DP-1").length, 0);
        r.close();
    }

    function t_startup() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        const c = r.ws.open({ cls: "kate", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 3, "three windows become three stages");
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b), sc = r.sm.stageOfWindow(c);
        check(!!sa && !!sb && !!sc, "all windows adopted");
        eq(r.sm.active.get(ctx1), sc.id, "focused window's stage is shown");
        check(!c.minimized && a.minimized && b.minimized, "only the active stage is visible");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 2, "two stages in strip");
        eq(strip[0].id, sb.id, "strip ordered by recency");
        eq(strip[1].id, sa.id, "older stage second");
        eq(strip[0].count, 1, "stage count");
        eq(strip[0].windows.length, 1, "thumbnail windows");
        eq(strip[0].windows[0], b, "thumbnail is the window object");
        eq(strip[0].title, "b", "title comes from caption");
        eq(r.sm.stripStages("DP-2").length, 0, "other output's strip is empty");
        r.close();
    }

    function t_switch_and_shortcuts() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        const c = r.ws.open({ cls: "kate" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b), sc = r.sm.stageOfWindow(c);

        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "chosen stage active");
        check(!b.minimized && a.minimized && c.minimized, "only chosen stage visible");
        eq(r.ws.activeWindow, b, "focus moved to chosen stage");
        eq(r.sm.stripStages("DP-1").length, 2, "strip still has two stages");
        eq(r.sm.stripStages("DP-1")[0].id, sc.id, "most recently left stage at top");

        r.sm.switchToPrevious("DP-1");
        r.flush();
        eq(r.sm.active.get(ctx1), sc.id, "previous stage is the last used one");
        check(!c.minimized && a.minimized && b.minimized, "previous stage visible");
        r.sm.switchToPrevious("DP-1");
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "previous toggles back");

        // Cycle in creation order: sb -> sc -> sa -> sb
        r.sm.cycleStages("DP-1");
        r.flush();
        eq(r.sm.active.get(ctx1), sc.id, "cycle goes to the next created stage");
        r.sm.cycleStages("DP-1");
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "cycle wraps around");
        check(!a.minimized && b.minimized && c.minimized, "cycled stage visible");
        r.close();
    }

    function t_new_window() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();

        const c = r.ws.add({ cls: "dolphin" });
        r.flush();
        eq(r.sm.stages.size, 3, "new window gets its own stage");
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(c).id, "new window's stage takes over");
        check(!c.minimized && a.minimized && b.minimized, "previous stage hidden");
        eq(r.ws.activeWindow, c, "new window focused");

        const m = r.ws.add({ cls: "gimp", minimized: true });
        r.flush();
        eq(r.sm.stages.size, 4, "window that starts minimized gets a stage");
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(c).id, "active stage unchanged");
        check(m.minimized, "minimized window left minimized");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 3, "its stage is listed in the strip");
        check(strip.some(s => s.id === r.sm.stageOfWindow(m).id), "minimized stage in strip");
        r.close();
    }

    function t_focus_autoswitch_and_restore() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        eq(r.sm.active.get(ctx1), sb.id, "b active");
        check(a.minimized && !b.minimized, "a hidden");

        // Taskbar or Alt+Tab focuses the hidden window.
        r.ws.setActive(a);
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "focusing a hidden window switches to its stage");
        check(!a.minimized && b.minimized, "a visible, b hidden");

        r.ws.setActive(b);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id);

        // Someone else restores a window we hid (taskbar unminimize).
        a.minimized = false;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "externally restored window switches to its stage");
        check(!a.minimized && b.minimized, "a visible again");
        r.close();
    }

    function t_autoswitch_off() {
        const r = makeRig({ AutoSwitchOnFocus: false });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sb = r.sm.stageOfWindow(b);
        r.ws.setActive(a);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "auto-switch off keeps the shown stage");
        check(!a.minimized && !b.minimized, "focused hidden window is made visible on top");
        r.sm.switchTo(sb.id);
        r.flush();
        check(a.minimized, "it is hidden again on the next switch");
        eq(r.sm.active.get(ctx1), sb.id);
        r.close();
    }

    function t_grouping() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 2, "two stages to begin with");
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        eq(r.sm.active.get(ctx1), sb.id);

        check(r.sm.addActiveToPrevious(), "addActiveToPrevious succeeds");
        r.flush();
        eq(r.sm.stages.size, 1, "b moved into a's stage, its old stage is gone");
        eq(sa.members.length, 2, "stage holds both windows");
        eq(sa.members[0], r.sm.platform.id(b), "moved window is most recent");
        const aff = r.sm.exportAffinity();
        check(aff.kate !== undefined && aff.firefox !== undefined, "both classes remembered");
        eq(aff.kate, aff.firefox, "grouped classes share a token");

        const c = r.ws.add({ cls: "kate", caption: "c" });
        r.flush();
        eq(r.sm.stages.size, 1, "new window of a grouped app joins the stage");
        eq(r.sm.stageOfWindow(c).id, sa.id);
        eq(sa.members[0], r.sm.platform.id(c), "new window is most recent");
        check(!c.minimized && !a.minimized && !b.minimized, "whole stage visible");

        check(r.sm.splitActive(), "splitActive succeeds");
        r.flush();
        eq(r.sm.stages.size, 2, "split creates a new stage");
        const sc = r.sm.stageOfWindow(c);
        check(sc.id !== sa.id, "c in its own stage");
        eq(sc.members.length, 1, "split stage holds one window");
        eq(r.sm.active.get(ctx1), sa.id, "old stage stays on screen");
        check(c.minimized && !a.minimized && !b.minimized, "split-off window goes to strip");
        eq(r.sm.stripStages("DP-1")[0].id, sc.id, "split stage on top of strip");
        const aff2 = r.sm.exportAffinity();
        check(aff2.kate === undefined, "split removed kate from the group");
        check(aff2.firefox !== undefined, "firefox keeps its token");

        // Drag the split-off stage onto the shown stage.
        check(r.sm.mergeIntoActive(sc.id), "mergeIntoActive succeeds");
        r.flush();
        eq(r.sm.stages.size, 1, "merged back into one stage");
        eq(sa.members.length, 3, "all three windows in the shown stage");
        check(!c.minimized && !a.minimized && !b.minimized, "merged window visible again");
        eq(r.sm.exportAffinity().kate, r.sm.exportAffinity().firefox, "classes grouped again");

        const d = r.ws.add({ cls: "kate", caption: "d" });
        r.flush();
        eq(r.sm.stages.size, 1, "new window of merged app joins the stage");
        eq(r.sm.stageOfWindow(d).id, sa.id);
        check(!r.sm.addActiveToPrevious(), "nothing to group with when only one stage exists");
        r.close();
    }

    function t_persisted_groups() {
        const r = makeRig({}, { kate: 7, firefox: 7 });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        const c = r.ws.open({ cls: "gimp" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 2, "saved grouping puts kate and firefox in one stage");
        eq(r.sm.stageOfWindow(a).id, r.sm.stageOfWindow(b).id, "kate and firefox share a stage");
        check(r.sm.stageOfWindow(c).id !== r.sm.stageOfWindow(a).id, "gimp has its own stage");
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(a).id, "active window's stage shown");
        eq(r.sm.exportAffinity().kate, 7, "persisted token kept");
        eq(r.sm.nextToken, 8, "next token continues after persisted ones");
        r.close();
    }

    function t_strip_cap() {
        const r = makeRig({ MaxVisibleStages: 2 });
        for (let i = 0; i < 5; i++) r.ws.open({ cls: "app" + i });
        r.ws.setActive(r.ws.windows[4]);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 5, "five stages");
        eq(r.sm.stripStages("DP-1").length, 2, "strip capped at MaxVisibleStages");
        const ids = r.sm.stripStages("DP-1").map(s => s.id);
        eq(new Set(ids).size, 2, "two distinct stages listed");
        r.close();
    }

    function t_stash_desktop() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        const desktop = r.ws.open({ desktopWindow: true, normalWindow: false });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(b).id);

        r.ws.setActive(desktop);
        r.flush();
        check(!r.sm.active.has(ctx1), "clicking the desktop stashes the shown stage");
        check(a.minimized && b.minimized, "all stages hidden");
        eq(r.sm.stripStages("DP-1").length, 2, "every stage sits in the strip");
        eq(r.sm.stripStages("DP-1")[0].id, r.sm.stageOfWindow(b).id, "stashed stage is most recent");

        const strip = r.sm.stripStages("DP-1");
        r.sm.switchTo(strip[1].id);
        r.flush();
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(a).id, "picking a strip stage un-stashes");
        check(!a.minimized && b.minimized, "picked stage visible, other hidden");
        r.close();
    }

    function t_clearance() {
        // Shrink policy (default) on a maximized window.
        const r = makeRig({ StripWidth: 180, MaximizedPolicy: 0 });
        const m = r.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        r.ws.setActive(m);
        r.sm.start();
        r.flush();
        geomIs(m.frameGeometry, 180, 0, 1740, 1080, "maximized window shrunk to clear the strip");
        check(r.sm.adjusted.has(r.sm.platform.id(m)), "window tracked as adjusted");
        r.sm.setStripVisible(false);
        r.flush();
        eq(m.maximizeHistory.length, 2, "maximize state restored when strip hidden");
        check(m.maximizeHistory[0][0] === false && m.maximizeHistory[0][1] === false, "unmaximized first");
        check(m.maximizeHistory[1][0] === true && m.maximizeHistory[1][1] === true, "re-maximized second");
        eq(r.sm.adjusted.size, 0, "adjusted set cleared");
        r.close();

        // Normal wide window: shift right and shrink to fit.
        const r2 = makeRig({ StripWidth: 200 });
        const n = r2.ws.open({ cls: "kate", geometry: { x: 0, y: 20, width: 1920, height: 500 } });
        r2.ws.setActive(n);
        r2.sm.start();
        r2.flush();
        geomIs(n.frameGeometry, 200, 20, 1720, 500, "wide normal window shifted and shrunk");
        r2.close();

        // Normal narrow window: just shifted.
        const r3 = makeRig({ StripWidth: 180 });
        const q = r3.ws.open({ cls: "kate", geometry: { x: 50, y: 20, width: 900, height: 500 } });
        r3.ws.setActive(q);
        r3.sm.start();
        r3.flush();
        geomIs(q.frameGeometry, 180, 20, 900, 500, "narrow window shifted right");
        r3.close();

        // Offset policy: move right, keep size.
        const r4 = makeRig({ StripWidth: 180, MaximizedPolicy: 1 });
        const x = r4.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        r4.ws.setActive(x);
        r4.sm.start();
        r4.flush();
        geomIs(x.frameGeometry, 180, 0, 1920, 1080, "offset policy shifts without shrinking");
        r4.close();

        // Leave-alone policy: untouched, strip will slide away.
        const r5 = makeRig({ StripWidth: 180, MaximizedPolicy: 2 });
        const y = r5.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        r5.ws.setActive(y);
        r5.sm.start();
        r5.flush();
        geomIs(y.frameGeometry, 0, 0, 1920, 1080, "leave-alone policy does not touch the window");
        r5.close();

        // Clearance disabled.
        const r6 = makeRig({ StripWidth: 180, KeepWindowsClear: false });
        const z = r6.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        r6.ws.setActive(z);
        r6.sm.start();
        r6.flush();
        geomIs(z.frameGeometry, 0, 0, 1920, 1080, "keepClear=false leaves window alone");
        r6.close();

        // Quick-tiled window counts as edge-attached.
        const r7 = makeRig({ StripWidth: 180 });
        const t = r7.ws.open({ cls: "kate", tile: { x: 0 }, geometry: { x: 0, y: 0, width: 960, height: 1080 } });
        r7.ws.setActive(t);
        r7.sm.start();
        r7.flush();
        geomIs(t.frameGeometry, 180, 0, 780, 1080, "quick-tiled window cleared from strip");
        r7.close();

        // A window that already clears the strip is untouched.
        const r8 = makeRig({ StripWidth: 180 });
        const w = r8.ws.open({ cls: "kate", geometry: { x: 200, y: 40, width: 800, height: 600 } });
        r8.ws.setActive(w);
        r8.sm.start();
        r8.flush();
        geomIs(w.frameGeometry, 200, 40, 800, 600, "already clear window untouched");
        r8.close();
    }

    function t_strip_cover() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", geometry: { x: 180, y: 0, width: 1740, height: 1080 } });
        const b = r.ws.open({ cls: "firefox", geometry: { x: 400, y: 100, width: 800, height: 600 } });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "window clear of the strip");

        a.frameGeometry = { x: 0, y: 0, width: 1740, height: 1080 };
        eq(r.sm.stripCover("DP-1", 0, 180), 1, "shown window overlapping strip counts as cover");
        a.frameGeometry = { x: 170, y: 0, width: 1740, height: 1080 };
        eq(r.sm.stripCover("DP-1", 0, 180), 1, "partial overlap counts");
        a.frameGeometry = { x: 180, y: 0, width: 1740, height: 1080 };
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "touching the strip edge does not count");

        const popup = r.ws.add({ cls: "plasmashell", normalWindow: false, appletPopup: true, geometry: { x: 0, y: 0, width: 420, height: 300 } });
        r.ws.setActive(a);
        r.flush();
        eq(r.sm.stripCover("DP-1", 0, 180), 2, "applet popup over strip is popup cover");
        popup.minimized = true;
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "minimized popup no longer covers");
        popup.minimized = false;
        eq(r.sm.stripCover("DP-1", 0, 180), 2, "restored popup covers again");
        r.ws.close(popup);
        r.flush();
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "closed popup releases the strip");

        a.fullScreen = true;
        a.fullScreenChanged.emit();
        r.flush();
        check(r.sm.hasFullscreen("DP-1"), "fullscreen window detected");
        check(!r.sm.hasFullscreen("DP-2"), "other output not fullscreen");
        a.fullScreen = false;
        a.fullScreenChanged.emit();
        r.flush();
        check(!r.sm.hasFullscreen("DP-1"), "fullscreen cleared");
        r.close();
    }

    function t_floating_windows() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        const helper = r.ws.add({
            cls: "1password", caption: "Quick Access", resizeable: false, maximizable: false,
            geometry: { x: 0, y: 0, width: 420, height: 260 },
        });
        r.ws.setActive(a);
        r.flush();
        eq(r.sm.stages.size, 2, "floating helper gets no stage");
        eq(r.sm.stageOfWindow(helper), null, "helper not in any stage");
        check(!helper.minimized, "floating helper never hidden");
        eq(r.sm.stripCover("DP-1", 0, 180), 2, "helper over strip is popup-like cover");

        const c = r.ws.add({ cls: "gimp", geometry: { x: 500, y: 100, width: 600, height: 400 } });
        r.flush();
        eq(r.sm.stages.size, 3, "normal window after helper still staged");
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(c).id);
        check(!helper.minimized, "helper still floating after stage switch");
        r.ws.close(helper);
        r.flush();
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "helper gone, strip clear again");
        r.close();
    }

    function t_transients() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", geometry: { x: 200, y: 50, width: 1000, height: 700 } });
        const dlg = r.ws.open({ cls: "kate", transientFor: a, normalWindow: false, geometry: { x: 400, y: 200, width: 400, height: 300 } });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 2, "transient does not get its own stage");
        eq(r.sm.stageOfWindow(dlg), null, "transient not staged directly");
        check(!dlg.minimized, "dialog of active window stays visible");

        r.sm.switchTo(r.sm.stageOfWindow(b).id);
        r.flush();
        check(a.minimized && dlg.minimized && !b.minimized, "transient hides with its parent");

        r.ws.setActive(dlg);
        r.flush();
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(a).id, "focusing a dialog activates its parent's stage");
        check(!a.minimized && !dlg.minimized && b.minimized, "parent and dialog visible again");

        dlg.frameGeometry = { x: 0, y: 200, width: 400, height: 300 };
        eq(r.sm.stripCover("DP-1", 0, 180), 1, "transient overlapping strip counts as cover");
        r.close();
    }

    function t_remove() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        const c = r.ws.open({ cls: "gimp" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const sb = r.sm.stageOfWindow(b);

        r.ws.close(c);
        r.flush();
        eq(r.sm.stages.size, 2, "closed window's stage removed");
        eq(r.sm.active.get(ctx1), sb.id, "most recent remaining stage becomes active");
        check(!b.minimized && a.minimized, "remaining stage visible");
        eq(r.ws.activeWindow, b, "focus goes to remaining stage");

        r.sm.switchTo(r.sm.stageOfWindow(a).id);
        r.flush();
        r.ws.close(a);
        r.flush();
        eq(r.sm.stages.size, 1, "second closed stage removed");
        eq(r.sm.active.get(ctx1), sb.id, "falls back to the only stage left");
        check(!b.minimized, "last stage visible");

        r.ws.close(b);
        r.flush();
        eq(r.sm.stages.size, 0, "no stages left");
        check(!r.sm.active.has(ctx1), "no active stage when nothing is left");
        r.close();
    }

    function t_desktops() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", desktop: r.ws.desktops[0] });
        const b = r.ws.open({ cls: "firefox", desktop: r.ws.desktops[1] });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.active.get("DP-1|d1"), r.sm.stageOfWindow(a).id, "each desktop has its own active stage");
        eq(r.sm.active.get("DP-1|d2"), r.sm.stageOfWindow(b).id);
        check(!a.minimized && !b.minimized, "no window hidden across desktops");

        r.ws.setActive(a);
        r.flush();
        eq(r.sm.active.get("DP-1|d1"), r.sm.stageOfWindow(a).id);
        check(!a.minimized && !b.minimized, "focusing on desktop 1 leaves desktop 2 alone");

        r.ws.currentDesktop = r.ws.desktops[1];
        r.ws.currentDesktopChanged.emit();
        r.flush();
        eq(r.sm.stripStages("DP-1").length, 0, "desktop 2 has one stage, strip empty");

        const z = r.ws.add({ cls: "gimp" });
        r.flush();
        eq(r.sm.stageOfWindow(z).ctx, "DP-1|d2", "new window lands on the current desktop");
        eq(r.sm.active.get("DP-1|d2"), r.sm.stageOfWindow(z).id, "new window's stage active on desktop 2");
        check(!a.minimized, "switching on desktop 2 does not touch desktop 1");
        check(b.minimized && !z.minimized, "desktop 2 hides its previous stage");
        r.close();

        // Moving a window to another desktop moves its stage with it.
        const r2 = makeRig();
        const x = r2.ws.open({ cls: "kate" });
        const y = r2.ws.open({ cls: "firefox" });
        r2.ws.setActive(x);
        r2.sm.start();
        r2.flush();
        const sx = r2.sm.stageOfWindow(x);
        const sy = r2.sm.stageOfWindow(y);
        eq(sy.ctx, "DP-1|d1", "stage starts on desktop 1");
        y.desktops = [r2.ws.desktops[1]];
        r2.flush();
        eq(r2.sm.stageOfWindow(y).ctx, "DP-1|d2", "stage moved to window's new desktop context");
        eq(r2.sm.active.get("DP-1|d2"), sy.id, "moved stage active on its new desktop");
        check(!y.minimized, "window on other desktop is visible there");
        check(!x.minimized && r2.sm.active.get("DP-1|d1") === sx.id, "desktop 1 keeps its own active stage");
        r2.close();
    }

    function t_multi_output() {
        const r = makeRig();
        const d2 = r.ws.screens[1];
        const a = r.ws.open({ cls: "kate", output: r.ws.screens[0] });
        const b = r.ws.open({ cls: "firefox", output: r.ws.screens[0] });
        const c = r.ws.open({ cls: "gimp", output: d2 });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 3, "three windows on two outputs become three stages");
        eq(r.sm.active.get("DP-1|d1"), r.sm.stageOfWindow(b).id);
        eq(r.sm.active.get("DP-2|d1"), r.sm.stageOfWindow(c).id, "second output has its own active stage");
        check(!b.minimized && a.minimized, "DP-1 shows b and hides a");
        check(!c.minimized, "window on DP-2 is not hidden by switches on DP-1");
        eq(r.sm.stripStages("DP-1").length, 1, "DP-1 strip lists its other stage");
        eq(r.sm.stripStages("DP-2").length, 0, "DP-2 strip is empty");
        r.sm.switchTo(r.sm.stageOfWindow(a).id);
        r.flush();
        check(!a.minimized && b.minimized && !c.minimized, "switching on DP-1 leaves DP-2 alone");

        // Moving b to DP-2 splits its stage off into the other output's ctx.
        b.output = d2;
        b.outputChanged.emit();
        r.flush();
        eq(r.sm.stageOfWindow(b).ctx, "DP-2|d1", "moved window's stage follows it to the new output");
        check(r.sm.active.get("DP-2|d1") !== undefined, "new output ctx gets an active stage");
        r.close();
    }

    function t_shutdown() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        check(a.minimized && !b.minimized, "a hidden before shutdown");
        r.detach();
        r.sm.shutdown();
        r.flush();
        check(!a.minimized && !b.minimized, "shutdown restores every hidden window");
        const c = r.ws.add({ cls: "gimp" });
        r.flush();
        eq(r.sm.stages.size, 2, "detached manager ignores new windows");
        check(!c.minimized, "new window untouched after detach");
    }

    function t_hidden_desktop_strategy() {
        const r = makeRig({ HidingStrategy: 1 });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const hidden = r.sm.platform.findHiddenDesktop();
        check(!!hidden, "hidden desktop created on demand");
        eq(hidden.name, Core.HIDDEN_DESKTOP_NAME, "hidden desktop name");
        check(a.desktops.length === 1 && a.desktops[0] === hidden, "inactive stage parked on hidden desktop");
        check(!a.minimized, "desktop strategy never minimizes");
        check(b.desktops.length === 1 && b.desktops[0] === r.ws.desktops[0], "active window stays on its desktop");
        const sa = r.sm.stageOfWindow(a);
        eq(sa.ctx, "DP-1|d1", "stage keeps its original desktop context");
        eq(r.sm.stripStages("DP-1").length, 1, "parked stage is listed in the strip");

        r.sm.switchTo(sa.id);
        r.flush();
        check(a.desktops[0] === r.ws.desktops[0], "picked window returns to its original desktop");
        check(b.desktops[0] === hidden, "previous stage parked");

        const c = r.ws.add({ cls: "kate" });
        r.flush();
        eq(c.desktops[0], r.ws.desktops[0], "new window starts on the normal desktop");
        eq(r.sm.stageOfWindow(c).ctx, "DP-1|d1", "new window's stage in original ctx");
        eq(r.sm.stages.size, 3, "three stages");

        r.ws.currentDesktop = hidden;
        r.ws.currentDesktopChanged.emit();
        eq(r.ws.currentDesktop, r.ws.desktops[0], "navigation to hidden desktop is reverted");

        r.detach();
        r.sm.shutdown();
        r.flush();
        check(a.desktops[0] === r.ws.desktops[0] && b.desktops[0] === r.ws.desktops[0], "shutdown returns all windows to normal desktops");
        eq(r.sm.platform.findHiddenDesktop(), null, "hidden desktop removed");
        eq(r.ws.desktops.length, 2, "only real desktops remain");
    }

    function t_hidden_desktop_rescue() {
        const r = makeRig({ HidingStrategy: 1 });
        const hidden = r.ws.createDesktop(r.ws.desktops.length, Core.HIDDEN_DESKTOP_NAME);
        const stranded = r.ws.open({ cls: "kate", desktops: [hidden] });
        r.sm.start();
        r.flush();
        eq(stranded.desktops[0], r.ws.desktops[0], "stranded window rescued from hidden desktop");
        eq(r.sm.stages.size, 1, "rescued window gets a stage");
        check(!stranded.minimized, "rescued window stays visible");
        r.close();
    }

    function t_hidden_desktop_cleanup() {
        // Stopping cleanly while multiple stages exist on desktop strategy.
        const r = makeRig({ HidingStrategy: 1 });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        const c = r.ws.open({ cls: "gimp" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const hidden = r.sm.platform.findHiddenDesktop();
        check(!!hidden, "hidden desktop exists");
        check(a.desktops[0] === hidden && b.desktops[0] === hidden, "both inactive stages parked");
        r.sm.switchTo(r.sm.stageOfWindow(a).id);
        r.flush();
        check(b.desktops[0] === hidden && c.desktops[0] === hidden, "parked stages stay parked");
        check(a.desktops[0] === r.ws.desktops[0], "shown stage on normal desktop");
        r.detach();
        r.sm.shutdown();
        r.flush();
        check(a.desktops[0] === r.ws.desktops[0] && b.desktops[0] === r.ws.desktops[0] && c.desktops[0] === r.ws.desktops[0],
            "all windows back on normal desktop after shutdown");
        eq(r.ws.desktops.length, 2, "hidden desktop removed after shutdown");
    }

    function t_hidden_desktop_grouping() {
        const r = makeRig({ HidingStrategy: 1 });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        check(r.sm.addActiveToPrevious(), "grouping works on desktop strategy");
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        eq(r.sm.stages.size, 1, "one stage after grouping");
        check(a.desktops[0] === r.ws.desktops[0] && b.desktops[0] === r.ws.desktops[0],
            "both windows visible on normal desktop");
        eq(r.sm.active.get(ctx1), sa.id, "grouped stage active");
        const c = r.ws.add({ cls: "firefox" });
        r.flush();
        eq(r.sm.stages.size, 1, "new firefox window joins the grouped stage");
        eq(r.sm.stageOfWindow(c).id, sa.id, "joined the same stage");
        check(c.desktops[0] === r.ws.desktops[0], "new window on normal desktop");
        r.close();
    }

    function t_all_minimized_stage_restored() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        r.sm.addActiveToPrevious(); // merges a into b's stage? active is a, so target = b's stage
        r.flush();
        eq(r.sm.stages.size, 1, "merged into one stage");
        // User minimizes both windows by hand on the shown stage.
        a.minimized = true;
        b.minimized = true;
        r.flush();
        const s = r.sm.stageOfWindow(a);
        check(!!s && s.members.length === 2, "stage still holds both windows");
        // Another stage arrives and takes over, then we switch back.
        const c = r.ws.add({ cls: "gimp" });
        r.flush();
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(c).id, "new stage shown");
        r.sm.switchTo(s.id);
        r.flush();
        eq(r.sm.active.get(ctx1), s.id, "old stage picked from strip");
        check(!a.minimized && !b.minimized, "hand-minimized members restored when picked");
        r.close();
    }

    // -----------------------------------------------------------------------
    // Runner
    // -----------------------------------------------------------------------
    function runAll() {
        const tests = [
            ["config", t_config],
            ["classify", t_classify],
            ["empty start", t_empty_start],
            ["startup", t_startup],
            ["switch & shortcuts", t_switch_and_shortcuts],
            ["new window", t_new_window],
            ["focus auto-switch & restore", t_focus_autoswitch_and_restore],
            ["auto-switch off", t_autoswitch_off],
            ["grouping", t_grouping],
            ["persisted groups", t_persisted_groups],
            ["strip cap", t_strip_cap],
            ["stash on desktop click", t_stash_desktop],
            ["clearance", t_clearance],
            ["strip cover", t_strip_cover],
            ["floating windows", t_floating_windows],
            ["transients", t_transients],
            ["remove", t_remove],
            ["desktops", t_desktops],
            ["multi output", t_multi_output],
            ["shutdown", t_shutdown],
            ["hidden desktop strategy", t_hidden_desktop_strategy],
            ["hidden desktop rescue", t_hidden_desktop_rescue],
            ["hidden desktop cleanup", t_hidden_desktop_cleanup],
            ["hidden desktop grouping", t_hidden_desktop_grouping],
            ["restore hand-minimized stage", t_all_minimized_stage_restored],
        ];
        for (const [name, fn] of tests) {
            runner.current = name;
            const before = runner.failed;
            try {
                fn();
            } catch (e) {
                runner.failed++;
                console.log("  ERROR [" + name + "] " + e + (e && e.stack ? "\n" + e.stack : ""));
            }
            console.log((runner.failed === before ? "ok   " : "FAIL ") + name);
        }
        console.log("");
        console.log("passed: " + runner.passed + ", failed: " + runner.failed);
        Qt.exit(runner.failed ? 1 : 0);
    }

    Component.onCompleted: runAll()
}
