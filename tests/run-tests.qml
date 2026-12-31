// SPDX-License-Identifier: MIT
//
// Unit tests for the KStage core, run with the Qt QML runtime:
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

    function makeRig(rawConfig, persisted, tilingState) {
        // Existing unit tests explicitly assume Keep unless they opt into
        // another layout; defaultConfig() and the settings default are Cascade.
        rawConfig = Object.assign({ StageLayout: 0 }, rawConfig || {});
        const ws = new F.FakeWorkspace();
        const env = F.makeEnv(ws);
        const platform = Core.createKWinPlatform(env);
        const sm = new Core.StageManager(platform, Core.normalizeConfig(rawConfig || {}), persisted || null, tilingState || null);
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
        eq(d.stageStripGap, 0, "default tiled strip gap");
        eq(d.centerNewWindows, true, "default center new windows enabled");
        eq(d.tileAutoAdjust, true, "default tile auto-adjust enabled");
        eq(d.maxStages, 6, "default max stages");
        eq(d.strategy, "minimize", "default hiding strategy");
        eq(d.autoSwitch, true, "default autoSwitch");
        eq(d.clearancePolicy, 2, "default clearance policy leaves maximized windows alone");
        eq(d.keepClear, true, "default keepClear");
        eq(d.groupByClass, true, "default groupByClass");
        eq(d.floatFixedSize, true, "default floatFixedSize");
        eq(d.persistGroups, false, "default persistGroups");
        eq(d.stripVisible, true, "default stripVisible");
        eq(d.stripOnRight, false, "strip on the left by default");
        eq(d.tileRotation, 25, "apple-style tile rotation by default");
        eq(d.tileShadow, 0, "no tile shadow by default");
        eq(d.compactCountLabel, false, "full 'N windows' badge by default");
        eq(d.newWindowPolicy, 1, "new windows join the current stage by default");
        eq(d.stageLayout, 1, "stage layout cascades by default");

        const c = Core.normalizeConfig({
            StripWidth: "240", MaxVisibleStages: "3", HidingStrategy: "1", AutoSwitchOnFocus: "false",
            MaximizedPolicy: "2", KeepWindowsClear: "true", GroupByClass: 0,
            FloatFixedSizeWindows: "false", PersistGroups: true, ShowStripOnStart: "false",
            StripPosition: "1", TileRotation: "40", TileShadow: "60", WindowCountStyle: "1",
            NewWindowPolicy: "0", StageLayout: "1",
        });
        eq(c.stripWidth, 240, "string int parsed");
        eq(Core.normalizeConfig({ StageStripGap: 24 }).stageStripGap, 24, "strip gap parsed");
        eq(Core.normalizeConfig({ StageStripGap: -5 }).stageStripGap, 0, "strip gap clamped at minimum");
        eq(Core.normalizeConfig({ StageStripGap: 500 }).stageStripGap, 100, "strip gap clamped at maximum");
        eq(Core.normalizeConfig({ StageGap: 8 }).stageStripGap, 8, "StageGap alias parsed");
        eq(c.maxStages, 3, "string maxStages parsed");
        eq(c.strategy, "desktop", "strategy 1 is hidden desktop");
        eq(c.autoSwitch, false, "string false parsed");
        eq(c.clearancePolicy, 2, "policy parsed");
        eq(c.keepClear, true, "keepClear true");
        eq(c.groupByClass, false, "numeric 0 is false");
        eq(c.floatFixedSize, false, "string false floatFixedSize");
        eq(c.persistGroups, true, "bool persistGroups");
        eq(c.stripVisible, false, "string false stripVisible");
        eq(c.stripOnRight, true, "strip position 1 is the right edge");
        eq(c.tileRotation, 40, "tile rotation parsed");
        eq(c.tileShadow, 60, "tile shadow parsed");
        eq(c.compactCountLabel, true, "compact count label parsed");
        eq(c.newWindowPolicy, 0, "new window policy parsed");
        eq(c.stageLayout, 1, "cascade stage layout parsed");

        eq(Core.normalizeConfig({ StripWidth: 10 }).stripWidth, 80, "strip width clamped at minimum");
        eq(Core.normalizeConfig({ MaxVisibleStages: 0 }).maxStages, 1, "max stages clamped at minimum");
        eq(Core.normalizeConfig({ MaximizedPolicy: 9 }).clearancePolicy, 2, "policy clamped at maximum");
        eq(Core.normalizeConfig({ StripWidth: "abc" }).stripWidth, 180, "invalid int falls back to default");
        eq(Core.normalizeConfig({ TileRotation: 90 }).tileRotation, 60, "tile rotation clamped at maximum");
        eq(Core.normalizeConfig({ TileRotation: -5 }).tileRotation, 0, "tile rotation clamped at minimum");
        eq(Core.normalizeConfig({ TileShadow: 200 }).tileShadow, 100, "tile shadow clamped at maximum");
        eq(Core.normalizeConfig({ TileShadow: -10 }).tileShadow, 0, "tile shadow clamped at minimum");
        eq(Core.normalizeConfig({ NewWindowPolicy: 9 }).newWindowPolicy, 1, "unknown new window policy falls back to join current");
        eq(Core.normalizeConfig({ StageLayout: 9 }).stageLayout, 2, "stage layout clamped at maximum");
        eq(Core.normalizeConfig({ StageLayout: -5 }).stageLayout, 0, "stage layout clamped at minimum");
        eq(Core.normalizeConfig({ StageLayout: "abc" }).stageLayout, 1, "invalid stage layout falls back to cascade");
    }

    function t_stage_layout_cascade() {
        const r = makeRig({ StageLayout: 1 });
        const a = r.ws.open({ cls: "app", caption: "a", geometry: { x: 0, y: 0, width: 800, height: 600 } });
        const b = r.ws.open({ cls: "app", caption: "b", geometry: { x: 0, y: 0, width: 900, height: 500 } });
        const c = r.ws.open({ cls: "app", caption: "c", geometry: { x: 0, y: 0, width: 1000, height: 400 } });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).id, r.sm.stageOfWindow(c).id, "same-app windows share one stage");
        eq(r.sm.stageOfWindow(c).members[0], r.sm.platform.id(c), "focused window is front of the stage");
        // Work area after the 15 px edge reserve: 1905x1080 at (15, 0).
        // First window is centred keeping its own size; each later window is
        // centred on its size and stepped 64 px diagonally.
        geomIs(a.frameGeometry, 650, 240, 800, 600, "first window centred with its size");
        geomIs(b.frameGeometry, 664, 354, 900, 500, "second window cascaded with its size");
        geomIs(c.frameGeometry, 678, 468, 1000, 400, "third window cascaded with its size");
        check(r.ws.stackingOrder[r.ws.stackingOrder.length - 1] === c, "newest window is in front");
        r.close();
    }

    function t_stage_layout_cascade_new_windows() {
        const r = makeRig({ StageLayout: 1 });
        const a = r.ws.open({
            cls: "org.kde.dolphin", caption: "a",
            geometry: { x: 10, y: 20, width: 900, height: 650 },
        });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).members.length, 1, "single file manager window at start");
        geomIs(a.frameGeometry, 600, 215, 900, 650, "first window is centred with its size");

        // Opening the same app repeatedly (e.g. Super+E) joins the shown stage
        // and cascades only the newly added window in front of the first.
        const b = r.ws.add({
            cls: "org.kde.dolphin", caption: "b",
            geometry: { x: 50, y: 60, width: 700, height: 500 },
        });
        r.flush();
        eq(r.sm.stages.size, 1, "second file manager joins the same stage");
        geomIs(a.frameGeometry, 600, 215, 900, 650, "first window stays put");
        geomIs(b.frameGeometry, 764, 354, 700, 500, "new window cascaded in front");
        check(r.ws.stackingOrder[r.ws.stackingOrder.length - 1] === b, "new window is raised in front");

        const c = r.ws.add({
            cls: "org.kde.dolphin", caption: "c",
            geometry: { x: 30, y: 40, width: 800, height: 600 },
        });
        r.flush();
        eq(r.sm.stages.size, 1, "third file manager joins the same stage");
        geomIs(a.frameGeometry, 600, 215, 900, 650, "first window still untouched");
        geomIs(b.frameGeometry, 764, 354, 700, 500, "second window still untouched");
        geomIs(c.frameGeometry, 778, 368, 800, 600, "third window cascaded in front");
        check(r.ws.stackingOrder[r.ws.stackingOrder.length - 1] === c, "third window is raised in front");
        r.close();
    }

    function t_stage_layout_cascade_switch() {
        const r = makeRig({ StageLayout: 1, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a", geometry: { x: 0, y: 0, width: 800, height: 600 } });
        const b = r.ws.open({ cls: "kate", caption: "b", geometry: { x: 0, y: 0, width: 800, height: 600 } });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const stack = r.sm.stageOfWindow(a);
        eq(stack.id, r.sm.stageOfWindow(b).id, "same-app windows share one stage");
        geomIs(a.frameGeometry, 650, 240, 800, 600, "first cascade window placed");
        geomIs(b.frameGeometry, 714, 304, 800, 600, "second cascade window placed");

        const c = r.ws.add({
            cls: "firefox", caption: "c",
            geometry: { x: 0, y: 0, width: 1000, height: 400 },
        });
        r.flush();
        const other = r.sm.stageOfWindow(c);
        eq(r.sm.stages.size, 2, "different app opens its own stage");
        geomIs(c.frameGeometry, 550, 340, 1000, 400, "first window of the new stage is centred");

        // A manual move survives ordinary switching, and the remaining cascade
        // windows are not reset when their stage is shown again.
        b.frameGeometry = { x: 300, y: 120, width: 800, height: 600 };
        r.sm.switchTo(other.id);
        r.flush();
        r.sm.switchTo(stack.id);
        r.flush();
        geomIs(a.frameGeometry, 650, 240, 800, 600, "cascade window unchanged after switching back");
        geomIs(b.frameGeometry, 300, 120, 800, 600, "manual move unchanged after switching back");
        r.sm.switchTo(other.id);
        r.flush();
        geomIs(c.frameGeometry, 550, 340, 1000, 400, "other stage unchanged after switching back");
        r.close();
    }

    function t_cascade_still_works_with_center_setting() {
        // Cascade centres its first window in the stage area beside the strip
        // and still steps newly opened windows 64 px forward in each slot.
        const r = makeRig({ StageLayout: 1 });
        const a = r.ws.open({ cls: "kate", caption: "a", geometry: { x: 0, y: 0, width: 800, height: 600 } });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 650, 240, 800, 600, "cascade stage first window centred beside strip");
        const b = r.ws.add({ cls: "kate", caption: "b", geometry: { x: 100, y: 100, width: 800, height: 600 } });
        r.flush();
        eq(r.sm.stageOfWindow(b).id, r.sm.stageOfWindow(a).id, "new window joins cascade stage");
        geomIs(b.frameGeometry, 714, 304, 800, 600, "new window takes the next cascade slot");
        r.close();
    }

    function t_stage_layout_cascade_moved_window() {
        const r = makeRig({ StageLayout: 1, GroupByClass: false, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a", geometry: { x: 200, y: 100, width: 900, height: 650 } });
        const b = r.ws.open({ cls: "firefox", caption: "b", geometry: { x: 200, y: 100, width: 800, height: 600 } });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "two stages to start");
        geomIs(b.frameGeometry, 650, 240, 800, 600, "active stage window centred");

        check(r.sm.mergeIntoActive(sa.id), "merge into active succeeds");
        r.flush();
        eq(r.sm.stages.size, 1, "merged into one stage");
        geomIs(b.frameGeometry, 650, 240, 800, 600, "resident window stays put");
        geomIs(a.frameGeometry, 664, 279, 900, 650, "moved window cascaded with its size");
        check(r.ws.stackingOrder[r.ws.stackingOrder.length - 1] === a, "moved window is in front");
        eq(r.ws.activeWindow, a, "moved window is focused");
        r.close();
    }

    function t_tiling_layout_rects() {
        const area = { x: 180, y: 0, width: 1740, height: 1080 };
        const cols = Core.tilingLayoutRects({ kind: "columns" }, 3, area);
        geomIs(cols[0], 192, 12, 564, 1056, "column 1");
        geomIs(cols[1], 768, 12, 564, 1056, "column 2");
        geomIs(cols[2], 1344, 12, 564, 1056, "column 3");
        const rows = Core.tilingLayoutRects({ kind: "rows" }, 3, area);
        geomIs(rows[0], 192, 12, 1716, 344, "row 1");
        geomIs(rows[1], 192, 368, 1716, 344, "row 2");
        geomIs(rows[2], 192, 724, 1716, 344, "row 3");
        const main = Core.tilingLayoutRects({ kind: "main-left" }, 3, area);
        geomIs(main[0], 192, 12, 1056, 1056, "main window on the left");
        geomIs(main[1], 1260, 12, 648, 522, "stacked window 1 on the right");
        geomIs(main[2], 1260, 546, 648, 522, "stacked window 2 on the right");

        const custom = Core.tilingLayoutRects({
            kind: "custom",
            cells: [{ x: 0, y: 0, w: 0.5, h: 1 }, { x: 0.5, y: 0, w: 0.5, h: 1 }],
        }, 2, area);
        geomIs(custom[0], 180, 0, 870, 1080, "custom cell 1");
        geomIs(custom[1], 1050, 0, 870, 1080, "custom cell 2");

        // A single window is centred at 75% of the work area, not maximized.
        const single = Core.tilingLayoutRects({ kind: "grid" }, 1, area);
        geomIs(single[0], 398, 135, 1305, 810, "single window centred at 75%");
        const singleCols = Core.tilingLayoutRects({ kind: "columns" }, 1, area);
        geomIs(singleCols[0], 398, 135, 1305, 810, "single window centred for columns too");
        const singleMain = Core.tilingLayoutRects({ kind: "main-left" }, 1, area);
        geomIs(singleMain[0], 398, 135, 1305, 810, "single window centred for main layout too");
        const singleCustom = Core.tilingLayoutRects({
            kind: "custom", cells: [{ x: 0, y: 0, w: 0.5, h: 1 }],
        }, 1, area);
        geomIs(singleCustom[0], 398, 135, 1305, 810, "single window centred even for a custom layout");

        eq(Core.tilingLayoutPreviewRects({ kind: "grid" }).length, 4, "grid preview has 4 cells");
        eq(Core.tilingLayoutPreviewRects({ kind: "columns" }).length, 3, "columns preview has 3 cells");
        eq(Core.tilingLayoutPreviewRects({ kind: "rows" }).length, 3, "rows preview has 3 cells");
        eq(Core.tilingLayoutPreviewRects({ kind: "main-left" }).length, 3, "main preview has 3 cells");
    }

    function t_tiling_select_preset_and_untile() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        eq(r.sm.tilingLayoutId, "grid", "grid layout active by default");
        eq(r.sm.listTilingLayouts().length, 4, "four preset layouts");

        check(r.sm.selectTilingLayout("columns"), "select columns layout");
        r.flush();
        eq(r.sm.tilingLayoutId, "columns", "columns is active");
        geomIs(a.frameGeometry, 166, 12, 572, 1056, "a snapped to column 1");
        geomIs(b.frameGeometry, 750, 12, 572, 1056, "b snapped to column 2");
        geomIs(c.frameGeometry, 1334, 12, 572, 1056, "c snapped to column 3");

        r.sm.untile("DP-1");
        r.flush();
        eq(r.sm.config.stageLayout, Core.StageLayout.Tile, "untile leaves the global StageLayout setting alone");
        eq(r.sm.stageLayoutMode(r.sm.stageOfWindow(a)), Core.StageLayout.Cascade,
            "current stage switches to cascade");
        check(!r.sm.isStageTiled("DP-1"), "current stage is no longer tiled");
        // Cascade keeps the current sizes and re-centres the stack.
        geomIs(a.frameGeometry, 650, 240, 800, 600, "untiled window 1 cascaded with its original size");
        geomIs(b.frameGeometry, 714, 304, 800, 600, "untiled window 2 cascaded with its original size");
        geomIs(c.frameGeometry, 778, 368, 800, 600, "untiled window 3 cascaded with its original size");
        check(!r.sm.tilingSnap("DP-1"), "no snap preview after untile");
        r.close();
    }

    function t_tiling_single_window_centered() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 385, 135, 1316, 810, "single tiled window centred at 75%");
        check(r.sm.selectTilingLayout("columns", "DP-1"), "select columns for lone window");
        r.flush();
        geomIs(a.frameGeometry, 385, 135, 1316, 810, "lone window stays centred in columns layout");
        check(r.sm.selectTilingLayout("main-left", "DP-1"), "select main layout for lone window");
        r.flush();
        geomIs(a.frameGeometry, 385, 135, 1316, 810, "lone window stays centred in main layout");
        r.close();
    }

    function t_tiling_avoids_strip() {
        // A single tiled window is centred inside the work area that excludes
        // the strip, so the strip stays visible and is never covered.
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 385, 135, 1316, 810, "single tiled window is centred clear of the strip");
        check(a.frameGeometry.x >= 166, "single tiled window starts at or beyond the visible strip edge");
        eq(r.sm.stripCover("DP-1", 14, 166), 0, "single tiled window does not cover the strip");

        // Multiple tiled windows also stay entirely to the right of the strip.
        const b = r.ws.add({ cls: "app", caption: "b" });
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "first tiled window avoids the strip");
        geomIs(b.frameGeometry, 1043, 12, 865, 1056, "second tiled window avoids the strip");
        eq(r.sm.stripCover("DP-1", 14, 166), 0, "tiled grid does not cover the visible strip");
        check(a.frameGeometry.x >= 166 && b.frameGeometry.x >= 166,
            "all tiled windows clear the visible strip edge");
        r.close();

        // Right-edge strip: tiling reserves the right strip width instead.
        const rr = makeRig({ StageLayout: 2, StripPosition: 1 });
        const c = rr.ws.open({ cls: "app", caption: "c" });
        const d = rr.ws.open({ cls: "app", caption: "d" });
        rr.ws.setActive(d);
        rr.sm.start();
        rr.flush();
        geomIs(c.frameGeometry, 12, 12, 865, 1056, "right strip: first tiled window avoids the strip");
        geomIs(d.frameGeometry, 889, 12, 865, 1056, "right strip: second tiled window avoids the strip");
        eq(rr.sm.stripCover("DP-1", 1754, 1906), 0, "right tiled grid does not cover the visible strip");
        check(c.frameGeometry.x + c.frameGeometry.width <= 1754
            && d.frameGeometry.x + d.frameGeometry.width <= 1754,
            "right tiled windows end before the visible right strip");
        rr.close();

        // A lone window on the right strip is also centred clear of it.
        const rs = makeRig({ StageLayout: 2, StripPosition: 1 });
        const e = rs.ws.open({ cls: "app", caption: "e" });
        rs.ws.setActive(e);
        rs.sm.start();
        rs.flush();
        geomIs(e.frameGeometry, 219, 135, 1316, 810, "right strip: single tiled window is centred clear of the strip");
        eq(rs.sm.stripCover("DP-1", 1740, 1920), 0, "right strip: lone tiled window does not cover the strip");
        rs.close();
    }

    function t_multiwindow_stage_tile_visibility() {
        const r = makeRig({ GroupByClass: false, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        check(!r.sm.hasMultiwindowStage("DP-1"), "no multi-window stage at startup");
        check(!r.sm.hasMultiwindowStage("DP-2"), "other output has no multi-window stage");

        check(r.sm.mergeIntoActive(r.sm.stageOfWindow(a).id), "merge a second window into the shown stage");
        r.flush();
        check(r.sm.hasMultiwindowStage("DP-1"), "two-window active stage counts as multi-window");
        check(!r.sm.hasMultiwindowStage("DP-2"), "multi-window stage on DP-1 does not affect DP-2");

        check(r.sm.splitActive(), "split the active window back out");
        r.flush();
        check(!r.sm.hasMultiwindowStage("DP-1"), "all stages single again after split");

        // A hidden grouped stage still counts: switching to it enables tiling.
        const r2 = makeRig({ GroupByClass: false, NewWindowPolicy: 0 });
        const x = r2.ws.open({ cls: "kate", caption: "x" });
        const y = r2.ws.open({ cls: "firefox", caption: "y" });
        const z = r2.ws.open({ cls: "gimp", caption: "z" });
        r2.ws.setActive(z);
        r2.sm.start();
        r2.flush();
        check(!r2.sm.hasMultiwindowStage("DP-1"), "three single-window stages: no multi-window stage");
        const sx = r2.sm.stageOfWindow(x);
        const sy = r2.sm.stageOfWindow(y);
        check(r2.sm.mergeIntoStage(sx.id, sy.id), "merge two hidden stages into a hidden group");
        r2.flush();
        check(r2.sm.hasMultiwindowStage("DP-1"), "hidden grouped stage counts as multi-window");
        r2.close();
    }

    function t_tiling_only_current_stage() {
        const r = makeRig({ StageLayout: 0, GroupByClass: false, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        const c = r.ws.open({ cls: "gimp", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        const sc = r.sm.stageOfWindow(c);
        eq(r.sm.active.get(ctx1), sc.id, "current stage is c's");
        check(r.sm.mergeIntoActive(sa.id), "merge a into the current stage");
        r.flush();
        geomIs(b.frameGeometry, 400, 100, 800, 600, "other stage starts untouched");

        check(r.sm.selectTilingLayout("columns", "DP-1"), "select columns on current stage only");
        r.flush();
        eq(r.sm.config.stageLayout, Core.StageLayout.Keep, "global StageLayout untouched");
        check(r.sm.isStageTiled("DP-1"), "current stage tiled");
        eq(r.sm.activeTilingLayoutId("DP-1"), "columns", "current stage reports columns");
        geomIs(c.frameGeometry, 166, 12, 865, 1056, "resident current window takes left column");
        geomIs(a.frameGeometry, 1043, 12, 865, 1056, "merged current window takes right column");
        geomIs(b.frameGeometry, 400, 100, 800, 600, "other stage is not tiled");

        // Showing another stage must not tile it.
        r.sm.switchTo(sb.id);
        r.flush();
        check(!r.sm.isStageTiled("DP-1"), "other stage is not tiled when shown");
        geomIs(b.frameGeometry, 400, 100, 800, 600, "other stage keeps its geometry when shown");
        geomIs(a.frameGeometry, 1043, 12, 865, 1056, "hidden tiled stage keeps its arrangement");

        // Returning to the tiled stage keeps its tiling.
        r.sm.switchTo(sc.id);
        r.flush();
        check(r.sm.isStageTiled("DP-1"), "tiled stage is still tiled when shown again");
        geomIs(c.frameGeometry, 166, 12, 865, 1056, "tiled geometry persists");

        // A different layout chosen on the current stage replaces its layout.
        check(r.sm.selectTilingLayout("rows", "DP-1"), "select rows on current stage");
        r.flush();
        geomIs(c.frameGeometry, 166, 12, 1742, 522, "resident window takes top row");
        geomIs(a.frameGeometry, 166, 546, 1742, 522, "merged window takes bottom row");
        r.sm.switchTo(sb.id);
        r.flush();
        geomIs(b.frameGeometry, 400, 100, 800, 600, "other stage still untouched after layout change");

        // Untile applies to the current stage only.
        r.sm.switchTo(sc.id);
        r.flush();
        check(r.sm.untile("DP-1"), "untile current stage");
        r.flush();
        eq(r.sm.config.stageLayout, Core.StageLayout.Keep, "global StageLayout still untouched");
        check(!r.sm.isStageTiled("DP-1"), "current stage left tile mode");
        eq(r.sm.stageLayoutMode(sc), Core.StageLayout.Cascade, "current stage is cascade");
        r.sm.switchTo(sb.id);
        r.flush();
        geomIs(b.frameGeometry, 400, 100, 800, 600, "other stage unaffected by untile");
        r.close();
    }

    function t_tiling_snap_drag_and_rearrange() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        // Default grid: a=(166,12) cell0, b=(1043,12) cell1, c=(166,546) cell2.
        geomIs(a.frameGeometry, 166, 12, 865, 522, "a in cell 0");
        geomIs(b.frameGeometry, 1043, 12, 865, 522, "b in cell 1");
        geomIs(c.frameGeometry, 166, 546, 865, 522, "c in cell 2");
        check(!r.sm.tilingSnap("DP-1"), "no snap preview before dragging");

        // Drag c with its centre over cell 0.
        c.move = true;
        c.frameGeometry = { x: 100, y: 50, width: 852, height: 522 };
        const snap = r.sm.tilingSnap("DP-1");
        check(!!snap, "snap preview appears while moving");
        eq(snap && snap.cellIndex, 0, "snap preview targets cell under the centre");
        geomIs(snap && snap.rect, 166, 12, 865, 522, "snap preview covers cell 0");

        // KWin's interactiveMoveResizeStepped geometry can be ahead of
        // frameGeometry while dragging; the preview follows it too.
        c.interactiveMoveResizeStepped.emit({ x: 900, y: 30, width: 852, height: 522 });
        eq(r.sm.tilingSnap("DP-1").cellIndex, 1, "stepped geometry updates the snap preview");
        c.frameGeometry = { x: 100, y: 50, width: 852, height: 522 };
        eq(r.sm.tilingSnap("DP-1").cellIndex, 0, "frame geometry restores the preview cell");

        c.move = false;
        c.interactiveMoveResizeFinished.emit();
        r.flush();
        check(!r.sm.tilingSnap("DP-1"), "snap preview cleared on drop");
        geomIs(c.frameGeometry, 166, 12, 865, 522, "dragged window snapped to cell 0");
        geomIs(a.frameGeometry, 166, 546, 865, 522, "displaced window moved to cell 2");
        geomIs(b.frameGeometry, 1043, 12, 865, 522, "untouched window stayed in cell 1");

        // Dropping outside the work area leaves the window where it was put
        // and does not snap.
        a.move = true;
        a.frameGeometry = { x: -900, y: -900, width: 852, height: 522 };
        check(!r.sm.tilingSnap("DP-1"), "no snap preview outside the work area");
        a.move = false;
        a.interactiveMoveResizeFinished.emit();
        r.flush();
        geomIs(a.frameGeometry, -900, -900, 852, 522, "outside drop is not snapped");
        r.close();
    }

    function t_tiling_custom_reorder_persist() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();

        check(r.sm.reorderTilingLayout(2, 0), "reorder layouts succeeds");
        eq(r.sm.listTilingLayouts()[0].id, "rows", "rows moved to the front");
        check(!r.sm.reorderTilingLayout(0, 99), "out-of-range reorder ignored");

        const custom = r.sm.saveCustomTilingLayout("DP-1");
        r.flush();
        check(!!custom, "custom layout saved");
        eq(custom && custom.id, "custom-1", "custom layout id");
        eq(custom && custom.name, "Custom 1", "custom layout name");
        eq(r.sm.tilingLayoutId, "custom-1", "saved layout becomes active");
        eq(r.sm.listTilingLayouts().length, 5, "presets plus custom layout");
        const state = r.sm.exportTilingState();
        eq(state.activeId, "custom-1", "active layout exported");
        eq(state.layouts[0].id, "rows", "saved order exported");
        r.close();

        const r2 = makeRig({ StageLayout: 2 }, null, state);
        const a2 = r2.ws.open({ cls: "app", caption: "a" });
        const b2 = r2.ws.open({ cls: "app", caption: "b" });
        const c2 = r2.ws.open({ cls: "app", caption: "c" });
        r2.ws.setActive(c2);
        r2.sm.start();
        r2.flush();
        eq(r2.sm.tilingLayoutId, "custom-1", "restored active layout");
        eq(r2.sm.listTilingLayouts()[0].id, "rows", "restored layout order");
        eq(r2.sm.listTilingLayouts()[4].id, "custom-1", "restored custom layout");
        // The saved cells reproduce the exact grid arrangement.
        geomIs(a2.frameGeometry, 166, 12, 865, 522, "custom layout restores a");
        geomIs(b2.frameGeometry, 1043, 12, 865, 522, "custom layout restores b");
        geomIs(c2.frameGeometry, 166, 546, 865, 522, "custom layout restores c");
        r2.close();
    }

    function t_tiling_rename_delete_custom() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const custom = r.sm.saveCustomTilingLayout("DP-1");
        r.flush();
        check(!!custom, "custom layout saved");
        eq(r.sm.listTilingLayouts().length, 5, "preset + custom");

        check(r.sm.renameTilingLayout("custom-1", "  My split  "), "custom layout renamed");
        eq(r.sm.listTilingLayouts()[4].name, "My split", "renamed name is trimmed and saved");
        check(!r.sm.renameTilingLayout("grid", "Renamed grid"), "preset cannot be renamed");
        check(!r.sm.renameTilingLayout("custom-1", "   "), "empty rename rejected");
        check(!r.sm.renameTilingLayout("missing", "Ghost"), "unknown layout ignored");
        eq(r.sm.listTilingLayouts()[0].name, "Grid", "preset name unchanged");
        check(!r.sm.deleteTilingLayout("grid"), "preset cannot be deleted");
        check(!r.sm.deleteTilingLayout("missing"), "unknown layout cannot be deleted");
        const state = r.sm.exportTilingState();
        eq(state.layouts[4].name, "My split", "renamed custom layout exported");
        const r2 = makeRig({ StageLayout: 2 }, null, state);
        eq(r2.sm.listTilingLayouts()[4].name, "My split", "renamed custom layout restored");
        r2.close();

        check(r.sm.deleteTilingLayout("custom-1"), "custom layout deleted");
        r.flush();
        eq(r.sm.listTilingLayouts().length, 4, "custom removed from list");
        eq(r.sm.tilingLayoutId, "grid", "deleted active layout falls back to grid");
        eq(r.sm.activeTilingLayoutId("DP-1"), "grid", "stage layout falls back to grid");
        geomIs(a.frameGeometry, 166, 12, 865, 522, "stage retiled with fallback grid (a)");
        geomIs(b.frameGeometry, 1043, 12, 865, 522, "stage retiled with fallback grid (b)");
        geomIs(c.frameGeometry, 166, 546, 865, 522, "stage retiled with fallback grid (c)");
        r.close();
    }

    function t_desktop_click_behind_strip() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 865, 522, "tiled before desktop click (a)");
        geomIs(c.frameGeometry, 166, 546, 865, 522, "tiled before desktop click (c)");

        check(r.sm.desktopClicked("DP-1"), "desktop click behind strip handled");
        r.flush();
        check(!r.sm.active.has(ctx1), "desktop click stashes the shown stage");
        check(a.minimized && b.minimized && c.minimized, "all tiled windows in the stage minimized");
        eq(r.sm.stripStages("DP-1").length, 1, "stashed stage sits in the strip");
        check(!r.sm.desktopClicked("DP-1"), "desktop click with no active stage is a no-op");
        r.close();
    }

    function t_new_window_current_stage_over_class() {
        // Defaults: GroupByClass=true, NewWindowPolicy=1. A new Dolphin window
        // (e.g. Super+E) must join the current stage, not another stage that
        // already has Dolphin windows.
        const r = makeRig();
        const oldDolphin = r.ws.open({ cls: "org.kde.dolphin", caption: "Downloads — Dolphin" });
        const firefox = r.ws.open({ cls: "firefox", caption: "Firefox" });
        r.ws.setActive(firefox);
        r.sm.start();
        r.flush();
        const sd = r.sm.stageOfWindow(oldDolphin);
        const sf = r.sm.stageOfWindow(firefox);
        eq(r.sm.stages.size, 2, "two stages to start");
        eq(r.sm.active.get(ctx1), sf.id, "firefox stage is current");

        const newDolphin = r.ws.add({ cls: "org.kde.dolphin", caption: "Home — Dolphin" });
        r.flush();
        eq(r.sm.stages.size, 2, "new Dolphin adds no stage");
        eq(r.sm.stageOfWindow(newDolphin).id, sf.id, "new Dolphin joins the current stage");
        eq(r.sm.active.get(ctx1), sf.id, "current stage stays active");
        check(!firefox.minimized && !newDolphin.minimized && oldDolphin.minimized,
            "current stage remains visible, old Dolphin stays hidden");
        eq(sf.members[0], r.sm.platform.id(newDolphin), "new Dolphin is front of the current stage");
        r.close();

        // With NewWindowPolicy=0 the same-app stage is still preferred.
        const r2 = makeRig({ NewWindowPolicy: 0 });
        const d1 = r2.ws.open({ cls: "org.kde.dolphin", caption: "Downloads — Dolphin" });
        const ff = r2.ws.open({ cls: "firefox", caption: "Firefox" });
        r2.ws.setActive(ff);
        r2.sm.start();
        r2.flush();
        const s1 = r2.sm.stageOfWindow(d1);
        const d2 = r2.ws.add({ cls: "org.kde.dolphin", caption: "Home — Dolphin" });
        r2.flush();
        eq(r2.sm.stageOfWindow(d2).id, s1.id, "policy 0 joins the existing Dolphin stage");
        r2.close();
    }

    function t_untile_restores_original_sizes() {
        // Two differently sized windows are tiled, switched to another layout,
        // and untiled: Untile restores their original sizes before cascading.
        const r = makeRig({ StageLayout: 0 });
        const a = r.ws.open({ cls: "app", caption: "a", geometry: { x: 100, y: 80, width: 900, height: 650 } });
        const b = r.ws.open({ cls: "app", caption: "b", geometry: { x: 200, y: 150, width: 700, height: 500 } });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).id, r.sm.stageOfWindow(b).id, "two differently sized windows share a stage");
        geomIs(a.frameGeometry, 100, 80, 900, 650, "keep mode leaves the first window at its original size");
        geomIs(b.frameGeometry, 200, 150, 700, 500, "keep mode leaves the second window at its original size");

        check(r.sm.selectTilingLayout("columns", "DP-1"), "tile the stage with columns");
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "first window takes its tiled column size");
        geomIs(b.frameGeometry, 1043, 12, 865, 1056, "second window takes its tiled column size");

        // Picking another layout must not overwrite the captured originals.
        check(r.sm.selectTilingLayout("rows", "DP-1"), "switch the tiled stage to rows");
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 1742, 522, "first window takes its tiled row size");
        geomIs(b.frameGeometry, 166, 546, 1742, 522, "second window takes its tiled row size");

        check(r.sm.untile("DP-1"), "untile the stage");
        r.flush();
        eq(r.sm.stageLayoutMode(r.sm.stageOfWindow(a)), Core.StageLayout.Cascade, "stage returns to cascade");
        geomIs(a.frameGeometry, 600, 215, 900, 650, "first window returns to its original size and is cascaded");
        geomIs(b.frameGeometry, 764, 354, 700, 500, "second window returns to its original size and is cascaded");

        // A second tile/untile cycle restores the original sizes again.
        check(r.sm.selectTilingLayout("columns", "DP-1"), "tile the stage a second time");
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "first window tiled again");
        geomIs(b.frameGeometry, 1043, 12, 865, 1056, "second window tiled again");
        check(r.sm.untile("DP-1"), "untile the stage a second time");
        r.flush();
        geomIs(a.frameGeometry, 600, 215, 900, 650, "first window returns to its original size after a second cycle");
        geomIs(b.frameGeometry, 764, 354, 700, 500, "second window returns to its original size after a second cycle");
        r.close();

        // A window added while the stage is tiled also gets its own pre-tile
        // size restored, not the size of the tile it was given.
        const r2 = makeRig({ StageLayout: 2 });
        const c = r2.ws.open({ cls: "app", caption: "c", geometry: { x: 100, y: 100, width: 800, height: 600 } });
        r2.ws.setActive(c);
        r2.sm.start();
        r2.flush();
        geomIs(c.frameGeometry, 385, 135, 1316, 810, "single tiled window centred at 75%");
        const d = r2.ws.add({ cls: "app", caption: "d", geometry: { x: 50, y: 60, width: 700, height: 500 } });
        r2.flush();
        eq(r2.sm.stageOfWindow(d).id, r2.sm.stageOfWindow(c).id, "new window joins the tiled stage");
        geomIs(c.frameGeometry, 166, 12, 865, 1056, "resident window re-tiled");
        geomIs(d.frameGeometry, 1043, 12, 865, 1056, "new window tiled");
        check(r2.sm.untile("DP-1"), "untile the stage with the newly added window");
        r2.flush();
        geomIs(c.frameGeometry, 650, 240, 800, 600, "resident window returns to its pre-tile size");
        geomIs(d.frameGeometry, 764, 354, 700, 500, "newly added window returns to its own pre-tile size");
        r2.close();
    }

    function t_new_window_minimized_mode_no_grouping() {
        // Stashed desktop (all stages minimized to the strip): opening another
        // Dolphin must create its own stage, not join the old Dolphin tile.
        const r = makeRig();
        const d1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f = r.ws.open({ cls: "firefox", caption: "firefox" });
        r.ws.setActive(d1);
        r.sm.start();
        r.flush();
        const sd1 = r.sm.stageOfWindow(d1);
        const sf = r.sm.stageOfWindow(f);
        r.ws.setActive(f);
        r.flush();
        eq(r.sm.active.get(ctx1), sf.id, "Firefox stage is shown");
        const desktop = r.ws.open({ desktopWindow: true, normalWindow: false });
        r.ws.setActive(desktop);
        r.flush();
        check(!r.sm.active.has(ctx1), "desktop click puts the desktop in minimized mode");

        const d2 = r.ws.add({ cls: "org.kde.dolphin", caption: "two" });
        r.flush();
        const sd2 = r.sm.stageOfWindow(d2);
        check(!!sd2 && sd2.id !== sd1.id, "new Dolphin in minimized mode does not join the old same-app tile");
        eq(r.sm.stages.size, 3, "new Dolphin gets a fresh stage");
        eq(r.sm.active.get(ctx1), sd2.id, "new Dolphin's stage is shown");
        check(!d2.minimized, "new Dolphin is visible");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 2, "the two old stages remain in the strip");
        check(strip.some(s => s.id === sd1.id) && strip.some(s => s.id === sf.id),
            "old Dolphin and Firefox tiles stay separate");
        r.close();

        // All stages minimized one by one (last minimize puts KStage into the
        // same no-active-stage state): opening a similar app still gets its own
        // stage instead of reviving the old tile.
        const r2 = makeRig();
        const old = r2.ws.open({ cls: "org.kde.dolphin", caption: "old" });
        r2.ws.setActive(old);
        r2.sm.start();
        r2.flush();
        const sOld = r2.sm.stageOfWindow(old);
        old.minimized = true;
        r2.flush();
        check(!r2.sm.active.has(ctx1), "minimizing the last window leaves no shown stage");
        const fresh = r2.ws.add({ cls: "org.kde.dolphin", caption: "fresh" });
        r2.flush();
        const sFresh = r2.sm.stageOfWindow(fresh);
        check(!!sFresh && sFresh.id !== sOld.id, "new Dolphin after minimizing everything stays separate");
        eq(r2.sm.stages.size, 2, "both Dolphin stages exist");
        eq(r2.sm.active.get(ctx1), sFresh.id, "new Dolphin's stage is shown");
        check(r2.sm.stripStages("DP-1").some(s => s.id === sOld.id), "old Dolphin remains in the strip");
        r2.close();

        // Policy 0 (new windows normally join the app's existing stage) must
        // still not auto-group while in minimized mode.
        const r3 = makeRig({ NewWindowPolicy: 0 });
        const o3 = r3.ws.open({ cls: "org.kde.dolphin", caption: "old" });
        r3.ws.setActive(o3);
        r3.sm.start();
        r3.flush();
        const so3 = r3.sm.stageOfWindow(o3);
        o3.minimized = true;
        r3.flush();
        check(!r3.sm.active.has(ctx1), "policy 0 stage minimized to strip");
        const n3 = r3.ws.add({ cls: "org.kde.dolphin", caption: "new" });
        r3.flush();
        const sn3 = r3.sm.stageOfWindow(n3);
        check(!!sn3 && sn3.id !== so3.id, "policy 0 new window in minimized mode does not join the old app tile");
        eq(r3.sm.active.get(ctx1), sn3.id, "policy 0 new window's stage takes over");
        r3.close();

        // A same-app window that starts minimized gets its own strip tile even
        // while another stage of that app is shown.
        const r4 = makeRig();
        const shown = r4.ws.open({ cls: "org.kde.dolphin", caption: "shown" });
        r4.ws.setActive(shown);
        r4.sm.start();
        r4.flush();
        const sShown = r4.sm.stageOfWindow(shown);
        const parkedNew = r4.ws.add({ cls: "org.kde.dolphin", caption: "min", minimized: true });
        r4.flush();
        const sParkedNew = r4.sm.stageOfWindow(parkedNew);
        check(!!sParkedNew && sParkedNew.id !== sShown.id, "same-app window that opens minimized gets its own stage");
        check(parkedNew.minimized, "minimized-on-open window stays minimized");
        eq(r4.sm.active.get(ctx1), sShown.id, "shown stage is unaffected");
        eq(r4.sm.stripStages("DP-1").filter(s => s.id === sParkedNew.id).length, 1,
            "minimized-on-open window is a separate strip tile");
        r4.close();
    }

    function t_strip_list_metrics() {
        // Short list: centered vertically, no scrolling.
        const short = Core.stripListMetrics(3, 1080, 103, 14, 14);
        eq(short.tileY, 313, "short list: Tiling layouts tile is vertically centered");
        eq(short.listY, 430, "short list: stages start below the tiling tile");
        eq(short.listHeight, 636, "short list: viewport reaches the bottom padding");
        eq(short.stageContentHeight, 337, "short list: collapsed stage content height");
        check(!short.scrollable, "short list is not scrollable");

        // Long list: starts at the top instead of overflowing vertically and
        // becomes scrollable.
        const long = Core.stripListMetrics(10, 1080, 103, 14, 14);
        eq(long.tileY, 14, "long list: Tiling layouts tile stays at the top");
        eq(long.listY, 131, "long list: stages start at the top below it");
        eq(long.listHeight, 935, "long list: viewport uses the remaining height");
        eq(long.stageContentHeight, 1156, "long list: all stage tiles keep their height");
        check(long.scrollable, "long list needs scrolling");
        check(long.stageContentHeight > long.listHeight, "long list content exceeds its viewport");
        eq(long.listY + long.listHeight, 1066, "long list viewport leaves the bottom padding");

        const empty = Core.stripListMetrics(0, 1080, 103, 14, 14);
        eq(empty.tileY, 489, "empty list: tiling tile is centered");
        eq(empty.stageContentHeight, 0, "empty list has no stage content");
        check(!empty.scrollable, "empty list is not scrollable");

        // No multi-window stages: the Tiling layouts tile is hidden and the
        // stage list takes the full strip height, centred normally.
        const noTile = Core.stripListMetrics(3, 1080, 103, 14, 14, false);
        check(!noTile.tileVisible, "hidden tiling tile reported");
        eq(noTile.listY, 372, "no tiling tile: stage list is centered");
        eq(noTile.listHeight, 694, "no tiling tile: list uses the reclaimed height");
        check(!noTile.scrollable, "no tiling tile, short list is not scrollable");

        const noTileLong = Core.stripListMetrics(10, 1080, 103, 14, 14, false);
        eq(noTileLong.listY, 14, "no tiling tile, long list: starts at the top padding");
        eq(noTileLong.listHeight, 1052, "no tiling tile, long list: uses the whole height");
        check(noTileLong.scrollable, "no tiling tile, long list is still scrollable");
    }

    function t_stage_layout_tile() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        // Tiled stages reserve the 180 px strip: work area 1740x1080 at (180, 0).
        // 3 windows -> 2x2 grid, gap 12: cells 865x522, flush with the visible strip edge.
        geomIs(a.frameGeometry, 166, 12, 865, 522, "oldest window in top-left tile");
        geomIs(b.frameGeometry, 1043, 12, 865, 522, "middle window in top-right tile");
        geomIs(c.frameGeometry, 166, 546, 865, 522, "focused window in bottom-left tile");
        r.close();
    }

    function t_new_window_opens_away_from_strip() {
        // Default Keep mode: a new window is centred beside the strip rather
        // than on the full screen, so it sits slightly away from the strip and
        // never hides it.
        const r = makeRig({ StripWidth: 180 });
        const a = r.ws.open({ cls: "kate", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 560, 240, 800, 600, "existing window stays where it was");
        const b = r.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        r.flush();
        geomIs(b.frameGeometry, 650, 240, 800, 600, "new window centred beside the strip");
        check(b.frameGeometry.x !== 560, "new window is not precisely screen-centred");
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "new window does not cover the strip");

        // A new window wider than the remaining area is fitted beside the strip.
        const c = r.ws.add({ cls: "gimp", geometry: { x: 40, y: 20, width: 1900, height: 500 } });
        r.flush();
        geomIs(c.frameGeometry, 180, 20, 1740, 500, "wide new window fits beside the strip");
        eq(r.sm.stripCover("DP-1", 0, 180), 0, "wide new window leaves the strip visible");
        r.close();

        // Right-edge strip: mirrored placement.
        const rr = makeRig({ StripWidth: 180, StripPosition: 1 });
        const d = rr.ws.open({ cls: "kate", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rr.ws.setActive(d);
        rr.sm.start();
        rr.flush();
        const e = rr.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rr.flush();
        geomIs(e.frameGeometry, 470, 240, 800, 600, "new window centred beside the right strip");
        eq(rr.sm.stripCover("DP-1", 1740, 1920), 0, "right strip stays visible");
        const ew = rr.ws.add({ cls: "gimp", geometry: { x: 0, y: 20, width: 1900, height: 500 } });
        rr.flush();
        geomIs(ew.frameGeometry, 0, 20, 1740, 500, "wide new window fits beside the right strip");
        eq(rr.sm.stripCover("DP-1", 1754, 1906), 0, "wide right-strip window leaves visible strip clear");

        // A newly opened maximized window is also pulled out from under the strip.
        const rm = makeRig({ StripWidth: 180 });
        const m0 = rm.ws.open({ cls: "kate", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rm.ws.setActive(m0);
        rm.sm.start();
        rm.flush();
        const mw = rm.ws.add({
            cls: "firefox", maximizeMode: 3,
            geometry: { x: 0, y: 0, width: 1920, height: 1080 },
        });
        rm.flush();
        geomIs(mw.frameGeometry, 180, 0, 1740, 1080, "wide new maximized window fitted beside strip");
        check(rm.sm.adjusted.has(rm.sm.platform.id(mw)), "shrunk new maximized window tracked for restore");
        eq(rm.sm.stripCover("DP-1", 14, 166), 0, "visible strip clear beside new maximized window");
        rm.close();

        // The strip column is reserved for the stage area even when hidden.
        const rh = makeRig({ StripWidth: 180, ShowStripOnStart: false });
        rh.sm.start();
        rh.flush();
        const h = rh.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rh.flush();
        geomIs(h.frameGeometry, 650, 240, 800, 600, "hidden strip: new window still centred in stage area");
        check(h.frameGeometry.x >= 180, "hidden strip column still reserved");
        rh.close();

        // Disabling center-new-windows leaves KWin placement untouched.
        const rc = makeRig({ StripWidth: 180, CenterNewWindows: false });
        rc.sm.start();
        rc.flush();
        const nc = rc.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rc.flush();
        geomIs(nc.frameGeometry, 560, 240, 800, 600, "CenterNewWindows=false uses KWin placement");
        rc.close();

        // Disabled keep-clear leaves new window geometry untouched.
        const rn = makeRig({ StripWidth: 180, KeepWindowsClear: false });
        const f = rn.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        rn.flush();
        geomIs(f.frameGeometry, 560, 240, 800, 600, "keepClear=false leaves new window alone");
        rr.close();
        rn.close();
    }

    function t_tiling_auto_adjust_resize() {
        // Resizing a tiled window edge adjusts its neighbour instead of
        // letting the windows overlap.
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        // Default gap 0: columns a=(166,12,865,1056), b=(1043,12,865,1056).
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "a tiled left");
        geomIs(b.frameGeometry, 1043, 12, 865, 1056, "b tiled right");

        // Shrink left window's right edge by 100 px: right window grows to fit.
        a.resize = true;
        a.interactiveMoveResizeStarted.emit();
        a.frameGeometry = { x: 166, y: 12, width: 765, height: 1056 };
        a.interactiveMoveResizeStepped.emit(a.frameGeometry);
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 765, 1056, "resized left window keeps its new width");
        geomIs(b.frameGeometry, 943, 12, 965, 1056, "neighbour grows left to fill the gap");
        a.resize = false;
        a.interactiveMoveResizeFinished.emit();
        r.flush();

        // Resize right window's left edge left by 100 px: left neighbour shrinks.
        b.resize = true;
        b.interactiveMoveResizeStarted.emit();
        b.frameGeometry = { x: 843, y: 12, width: 1065, height: 1056 };
        b.interactiveMoveResizeStepped.emit(b.frameGeometry);
        r.flush();
        geomIs(b.frameGeometry, 843, 12, 1065, 1056, "resized right window");
        geomIs(a.frameGeometry, 166, 12, 665, 1056, "left neighbour shrinks to fit");
        b.resize = false;
        b.interactiveMoveResizeFinished.emit();
        r.flush();
        check(a.frameGeometry.x + a.frameGeometry.width + 12 <= b.frameGeometry.x + 0.5,
            "tiled windows keep the gap and do not overlap after resize");
        r.close();

        // Turning the option off restores free individual resizing.
        const ro = makeRig({ StageLayout: 2, TileAutoAdjust: false });
        const c = ro.ws.open({ cls: "app", caption: "c" });
        const d = ro.ws.open({ cls: "app", caption: "d" });
        ro.ws.setActive(d);
        ro.sm.start();
        ro.flush();
        c.resize = true;
        c.interactiveMoveResizeStarted.emit();
        c.frameGeometry = { x: 166, y: 12, width: 1000, height: 1056 };
        c.interactiveMoveResizeStepped.emit(c.frameGeometry);
        c.resize = false;
        c.interactiveMoveResizeFinished.emit();
        ro.flush();
        geomIs(c.frameGeometry, 166, 12, 1000, 1056, "auto-adjust off: window resized freely");
        geomIs(d.frameGeometry, 1043, 12, 865, 1056, "auto-adjust off: neighbour unchanged");
        eq(ro.sm.tilingGutters("DP-1").length, 0, "auto-adjust off: no gutters");
        ro.close();
    }

    function t_tiling_gutters_drag() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        const c = r.ws.open({ cls: "app", caption: "c" });
        const d = r.ws.open({ cls: "app", caption: "d" });
        r.ws.setActive(d);
        r.sm.start();
        r.flush();
        // 4 windows -> 2x2 grid; vertical gutter between left and right cols,
        // horizontal gutter between top and bottom rows.
        const gs = r.sm.tilingGutters("DP-1");
        check(gs.length >= 2, "gutters exposed between tiled windows");
        const v = gs.find(g => g.orientation === "vertical");
        const h = gs.find(g => g.orientation === "horizontal");
        check(!!v && !!h, "vertical and horizontal gutters present");
        eq(v.rect.width, 12, "vertical gutter spans the tile gap");
        eq(h.rect.height, 12, "horizontal gutter spans the tile gap");
        check(r.sm.beginTilingGutterDrag("DP-1", v.id), "start vertical gutter drag");
        check(r.sm.adjustTilingGutter("DP-1", v.id, 100), "drag vertical gutter right");
        eq(r.sm.isTilingGutterDragging(), true, "gutter drag active");
        geomIs(a.frameGeometry, 166, 12, 965, 522, "left top window widens");
        geomIs(b.frameGeometry, 1143, 12, 765, 522, "right top window shifts and shrinks");
        geomIs(c.frameGeometry, 166, 546, 965, 522, "left bottom window widens too");
        geomIs(d.frameGeometry, 1143, 546, 765, 522, "right bottom window shifts and shrinks");
        check(a.frameGeometry.x + a.frameGeometry.width + 12 <= b.frameGeometry.x + 0.5,
            "vertical gutter keeps gap");
        check(r.sm.endTilingGutterDrag("DP-1"), "end vertical gutter drag");
        check(!r.sm.isTilingGutterDragging(), "gutter drag cleared");

        check(r.sm.beginTilingGutterDrag("DP-1", h.id), "start horizontal gutter drag");
        check(r.sm.adjustTilingGutter("DP-1", h.id, 60), "drag horizontal gutter down");
        geomIs(a.frameGeometry, 166, 12, 965, 582, "top window grows taller");
        geomIs(c.frameGeometry, 166, 606, 965, 462, "bottom window shifts and shrinks");
        geomIs(b.frameGeometry, 1143, 12, 765, 582, "top right window grows taller");
        geomIs(d.frameGeometry, 1143, 606, 765, 462, "bottom right window shifts and shrinks");
        check(a.frameGeometry.y + a.frameGeometry.height + 12 <= c.frameGeometry.y + 0.5,
            "horizontal gutter keeps gap");
        r.sm.endTilingGutterDrag("DP-1");

        // Main + stack: the main window borders both stacked windows in the
        // same vertical gutter and must move/resize only once.
        check(r.sm.selectTilingLayout("main-left", "DP-1"), "select main + stack");
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 1072, 1056, "main window initial");
        geomIs(b.frameGeometry, 1250, 12, 658, 344, "stack top initial");
        geomIs(c.frameGeometry, 1250, 368, 658, 344, "stack middle initial");
        const mv = r.sm.tilingGutters("DP-1").find(g => g.orientation === "vertical");
        check(!!mv, "main + stack vertical gutter exists");
        check(r.sm.beginTilingGutterDrag("DP-1", mv.id), "start main + stack gutter drag");
        check(r.sm.adjustTilingGutter("DP-1", mv.id, 100), "drag main + stack gutter");
        geomIs(a.frameGeometry, 166, 12, 1172, 1056, "main window widens once by 100");
        geomIs(b.frameGeometry, 1350, 12, 558, 344, "stack top shrinks once by 100");
        geomIs(c.frameGeometry, 1350, 368, 558, 344, "stack middle shrinks once by 100");
        r.sm.endTilingGutterDrag("DP-1");

        // A new named layout resets the manual cells.
        check(r.sm.selectTilingLayout("columns", "DP-1"), "select fresh layout after manual cells");
        r.flush();
        geomIs(a.frameGeometry, 166, 12, 426, 1056, "fresh layout ignores old gutter cells (1)");
        geomIs(b.frameGeometry, 604, 12, 426, 1056, "fresh layout ignores old gutter cells (2)");
        r.close();
    }

    function t_new_window_late_placement() {
        // KWin can apply the final geometry or maximize a few event-loop turns
        // after windowAdded (e.g. a browser restoring its wide window): keep
        // centring it in the stage area until the geometry settles.
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        const b = r.ws.add({ cls: "firefox", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        r.flush(1);
        geomIs(b.frameGeometry, 650, 240, 800, 600, "new window initially centred beside strip");
        // Simulate KWin applying its own wide placement on the next turn while
        // the new-window placement is still pending.
        b.frameGeometry = { x: 0, y: 40, width: 1920, height: 900 };
        r.flush();
        geomIs(b.frameGeometry, 180, 40, 1740, 900, "late wide placement re-centred and fitted to stage area");
        eq(r.sm.stripCover("DP-1", 14, 166), 0, "late wide window still leaves strip visible");

        // A late maximize is also pulled out from under the strip.
        const c = r.ws.add({ cls: "gimp", geometry: { x: 560, y: 240, width: 800, height: 600 } });
        r.flush(1);
        c.maximizeMode = 3;
        c.maximizedChanged.emit();
        c.frameGeometry = { x: 0, y: 0, width: 1920, height: 1080 };
        r.flush();
        geomIs(c.frameGeometry, 180, 0, 1740, 1080, "late maximize fitted beside strip");
        eq(r.sm.stripCover("DP-1", 14, 166), 0, "late maximized window leaves strip visible");

        // Once the user manually moves the new window, it is left alone.
        b.move = true;
        b.interactiveMoveResizeStepped.emit(b.frameGeometry);
        b.move = false;
        b.interactiveMoveResizeFinished.emit();
        r.flush();
        b.frameGeometry = { x: 40, y: 50, width: 900, height: 600 };
        r.flush();
        geomIs(b.frameGeometry, 40, 50, 900, 600, "manual move after placement is not overridden");
        r.close();
    }

    function t_tiling_strip_gap_setting() {
        // StageStripGap is measured from the visible strip edge (after the
        // strip's 14 px side padding) and applies to left and right strips.
        const r = makeRig({ StageLayout: 2, StripWidth: 180, StageStripGap: 5 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({ cls: "app", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        geomIs(a.frameGeometry, 171, 12, 862, 1056, "5 px gap: first tiled window");
        geomIs(b.frameGeometry, 1045, 12, 862, 1056, "5 px gap: second tiled window");
        eq(r.sm.stripCover("DP-1", 14, 166), 0, "5 px gap leaves visible strip clear");

        check(r.sm.selectTilingLayout("columns", "DP-1"), "select columns with narrow gap");
        r.flush();
        geomIs(a.frameGeometry, 171, 12, 862, 1056, "5 px gap column 1");
        geomIs(b.frameGeometry, 1045, 12, 862, 1056, "5 px gap column 2");

        check(r.sm.selectTilingLayout("rows", "DP-1"), "select rows with narrow gap");
        r.flush();
        geomIs(a.frameGeometry, 171, 12, 1737, 522, "5 px gap top row");
        geomIs(b.frameGeometry, 171, 546, 1737, 522, "5 px gap bottom row");
        r.close();

        const rr = makeRig({ StageLayout: 2, StripWidth: 180, StripPosition: 1, StageStripGap: 5 });
        const c = rr.ws.open({ cls: "app", caption: "c" });
        const d = rr.ws.open({ cls: "app", caption: "d" });
        rr.ws.setActive(d);
        rr.sm.start();
        rr.flush();
        geomIs(c.frameGeometry, 12, 12, 862, 1056, "right strip 5 px gap: first window");
        geomIs(d.frameGeometry, 886, 12, 862, 1056, "right strip 5 px gap: second window");
        check(d.frameGeometry.x + d.frameGeometry.width <= 1754,
            "right strip tiled window ends before the visible strip");
        eq(rr.sm.stripCover("DP-1", 1754, 1906), 0, "right visible strip stays clear");
        rr.close();
    }

    function t_stage_layout_keep_default() {
        const r = makeRig();
        const a = r.ws.open({ cls: "app" });
        const b = r.ws.open({ cls: "app" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).id, r.sm.stageOfWindow(b).id, "both windows in one stage");
        geomIs(a.frameGeometry, 400, 100, 800, 600, "keep default leaves first window alone");
        geomIs(b.frameGeometry, 400, 100, 800, 600, "keep default leaves second window alone");
        r.close();
    }

    function t_stage_layout_on_merge() {
        const r = makeRig({ StageLayout: 2, GroupByClass: false, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "two single-window stages to start");
        geomIs(a.frameGeometry, 400, 100, 800, 600, "hidden single window keeps its geometry");
        geomIs(b.frameGeometry, 385, 135, 1316, 810, "shown single window is centred at 75%");

        check(r.sm.mergeIntoActive(sa.id), "merge active succeeds");
        r.flush();
        eq(r.sm.stages.size, 1, "merged into one stage");
        // 2 windows -> 1x2 grid, gap 12: cells 865x1056 in the 1754x1080 tiled area at (166, 0), flush with the visible strip edge.
        geomIs(b.frameGeometry, 166, 12, 865, 1056, "resident window moves into left tile");
        geomIs(a.frameGeometry, 1043, 12, 865, 1056, "dragged window moves into right tile");

        // A manual adjustment is kept across ordinary switching.
        b.frameGeometry = { x: 300, y: 60, width: 700, height: 500 };
        const c = r.ws.add({ cls: "gimp", caption: "c" });
        r.flush();
        r.sm.switchTo(sb.id);
        r.flush();
        geomIs(b.frameGeometry, 300, 60, 700, 500, "manual arrangement survives switching back");
        r.close();
    }

    function t_stage_layout_skips_maximized() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "app", caption: "a" });
        const b = r.ws.open({
            cls: "app", caption: "b", maximizeMode: 3,
            geometry: { x: 0, y: 0, width: 1920, height: 1080 },
        });
        const c = r.ws.open({ cls: "app", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).id, r.sm.stageOfWindow(b).id, "all three in one stage");
        geomIs(b.frameGeometry, 0, 0, 1920, 1080, "maximized window is left alone");
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "first free window tiled left");
        geomIs(c.frameGeometry, 1043, 12, 865, 1056, "second free window tiled right");
        r.close();
    }

    function t_stage_layout_new_windows() {
        const r = makeRig({ StageLayout: 2 });
        const a = r.ws.open({ cls: "org.kde.dolphin", caption: "a" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        eq(r.sm.stageOfWindow(a).members.length, 1, "single file manager window at start");
        geomIs(a.frameGeometry, 385, 135, 1316, 810, "single window is centred at 75% instead of maximized");

        // Opening the same app repeatedly (e.g. Super+E) joins the shown stage
        // and retiles it each time instead of stacking windows in the centre.
        const b = r.ws.add({ cls: "org.kde.dolphin", caption: "b" });
        r.flush();
        eq(r.sm.stages.size, 1, "second file manager joins the same stage");
        geomIs(a.frameGeometry, 166, 12, 865, 1056, "first window takes the left tile");
        geomIs(b.frameGeometry, 1043, 12, 865, 1056, "new window takes the right tile");

        const c = r.ws.add({ cls: "org.kde.dolphin", caption: "c" });
        r.flush();
        eq(r.sm.stages.size, 1, "third file manager joins the same stage");
        geomIs(a.frameGeometry, 166, 12, 865, 522, "three windows retile the grid (1)");
        geomIs(b.frameGeometry, 1043, 12, 865, 522, "three windows retile the grid (2)");
        geomIs(c.frameGeometry, 166, 546, 865, 522, "three windows retile the grid (3)");
        r.close();
    }

    function t_stage_layout_hidden_stage() {
        const r = makeRig({ StageLayout: 2, GroupByClass: false, NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        const c = r.ws.open({ cls: "gimp", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        check(r.sm.mergeIntoStage(sa.id, sb.id), "merge hidden stage succeeds");
        r.flush();
        geomIs(a.frameGeometry, 400, 100, 800, 600, "hidden merged window is not moved yet");
        geomIs(b.frameGeometry, 400, 100, 800, 600, "hidden target window is not moved yet");
        r.sm.switchTo(sb.id);
        r.flush();
        geomIs(b.frameGeometry, 166, 12, 865, 1056, "target window tiled when stage is shown");
        geomIs(a.frameGeometry, 1043, 12, 865, 1056, "merged window tiled when stage is shown");
        r.close();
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
        const c = r.ws.open({ cls: "gimp", caption: "c" });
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
        const c = r.ws.open({ cls: "gimp" });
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
        const r = makeRig({ NewWindowPolicy: 0 });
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

    function t_new_window_join_current() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.active.get(ctx1), sb.id, "firefox stage shown");
        eq(r.sm.stages.size, 2, "two stages to start");

        // Opening a file from a file manager launches another app; it should
        // join the currently shown stage instead of taking over as a new one.
        const g = r.ws.add({ cls: "gimp", caption: "pic.png — GIMP" });
        r.flush();
        eq(r.sm.stageOfWindow(g).id, sb.id, "new window joins the current stage");
        eq(r.sm.stages.size, 2, "no new stage is created");
        eq(r.sm.active.get(ctx1), sb.id, "current stage stays active");
        check(!b.minimized && !g.minimized && a.minimized, "current stage stays visible, other stages stay hidden");
        eq(r.ws.activeWindow, g, "new window focused");
        eq(sb.members[0], r.sm.platform.id(g), "new window is front of the stage");
        const aff = r.sm.exportAffinity();
        eq(aff.gimp, aff.firefox, "new window's app joins the stage's group");

        // A window that starts minimized still gets its own tile in the strip.
        const m = r.ws.add({ cls: "krita", minimized: true });
        r.flush();
        check(r.sm.stageOfWindow(m).id !== sb.id, "minimized new window gets its own stage");
        check(m.minimized, "minimized new window stays minimized");

        // With no stage shown (desktop clicked), a new window opens on its own.
        const desktop = r.ws.open({ desktopWindow: true, normalWindow: false });
        r.ws.setActive(desktop);
        r.flush();
        check(!r.sm.active.has(ctx1), "desktop click stashes the stage");
        const k = r.ws.add({ cls: "inkscape", caption: "drawing.svg — Inkscape" });
        r.flush();
        const sk = r.sm.stageOfWindow(k);
        check(sk.id !== sb.id, "new window after stash gets its own stage");
        eq(r.sm.active.get(ctx1), sk.id, "its stage is shown");
        check(!k.minimized, "new window visible");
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
        geomIs(m.frameGeometry, 180, 0, 1740, 1080, "maximized window shrunk to the stage area beside the strip");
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
        geomIs(n.frameGeometry, 15, 20, 1905, 500, "wide normal window shifted and shrunk to the reserve");
        r2.close();

        // Normal narrow window: just shifted.
        const r3 = makeRig({ StripWidth: 180 });
        const q = r3.ws.open({ cls: "kate", geometry: { x: 5, y: 20, width: 900, height: 500 } });
        r3.ws.setActive(q);
        r3.sm.start();
        r3.flush();
        geomIs(q.frameGeometry, 15, 20, 900, 500, "narrow window shifted right past the reserve");
        r3.close();

        // Offset policy: move right, keep size.
        const r4 = makeRig({ StripWidth: 180, MaximizedPolicy: 1 });
        const x = r4.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        r4.ws.setActive(x);
        r4.sm.start();
        r4.flush();
        geomIs(x.frameGeometry, 180, 0, 1920, 1080, "offset policy shifts past the strip keeping size");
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
        const r7 = makeRig({ StripWidth: 180, MaximizedPolicy: 0 });
        const t = r7.ws.open({ cls: "kate", tile: { x: 0 }, geometry: { x: 0, y: 0, width: 960, height: 1080 } });
        r7.ws.setActive(t);
        r7.sm.start();
        r7.flush();
        geomIs(t.frameGeometry, 180, 0, 780, 1080, "quick-tiled window shrunk clear of the strip");
        r7.close();

        // A window that already clears the strip is untouched.
        const r8 = makeRig({ StripWidth: 180 });
        const w = r8.ws.open({ cls: "kate", geometry: { x: 200, y: 40, width: 800, height: 600 } });
        r8.ws.setActive(w);
        r8.sm.start();
        r8.flush();
        geomIs(w.frameGeometry, 200, 40, 800, 600, "already clear window untouched");
        r8.close();

        // Right-edge strip: mirrored clearance.
        const rr = makeRig({ StripWidth: 180, StripPosition: 1, MaximizedPolicy: 0 });
        const rm = rr.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        rr.ws.setActive(rm);
        rr.sm.start();
        rr.flush();
        geomIs(rm.frameGeometry, 0, 0, 1740, 1080, "maximized window shrunk beside the right strip");
        check(rr.sm.adjusted.has(rr.sm.platform.id(rm)), "right-shrunk window tracked");
        rr.close();

        const ro = makeRig({ StripWidth: 180, StripPosition: 1, MaximizedPolicy: 1 });
        const rx = ro.ws.open({ cls: "kate", maximizeMode: 3, geometry: { x: 0, y: 0, width: 1920, height: 1080 } });
        ro.ws.setActive(rx);
        ro.sm.start();
        ro.flush();
        geomIs(rx.frameGeometry, -180, 0, 1920, 1080, "right offset policy shifts left past the strip keeping size");
        ro.close();

        const rn = makeRig({ StripWidth: 180, StripPosition: 1 });
        const rw = rn.ws.open({ cls: "kate", geometry: { x: 1100, y: 20, width: 900, height: 500 } });
        rn.ws.setActive(rw);
        rn.sm.start();
        rn.flush();
        geomIs(rw.frameGeometry, 1005, 20, 900, 500, "normal window shifted left clear of right reserve");
        rn.close();

        const rw2 = makeRig({ StripWidth: 180, StripPosition: 1 });
        const rww = rw2.ws.open({ cls: "kate", geometry: { x: 0, y: 20, width: 1920, height: 500 } });
        rw2.ws.setActive(rww);
        rw2.sm.start();
        rw2.flush();
        geomIs(rww.frameGeometry, 0, 20, 1905, 500, "wide normal window shrunk for right reserve");
        rw2.close();

        const rc = makeRig({ StripWidth: 180, StripPosition: 1, KeepWindowsClear: false });
        const rcw = rc.ws.open({ cls: "kate", geometry: { x: 1700, y: 0, width: 220, height: 1080 } });
        rc.ws.setActive(rcw);
        rc.sm.start();
        rc.flush();
        eq(rc.sm.stripCover("DP-1", 1740, 1920), 1, "window overlapping right strip column is cover");
        eq(rc.sm.stripCover("DP-1", 0, 180), 0, "left column is clear with right strip");
        rc.close();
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
        const r = makeRig({ NewWindowPolicy: 0 });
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
        const r = makeRig({ NewWindowPolicy: 0 });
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

    function t_activities() {
        const r = makeRig();
        r.ws.currentActivity = "a1";
        const a = r.ws.open({ cls: "kate", caption: "a", activities: ["a1"] });
        const b = r.ws.open({ cls: "firefox", caption: "b", activities: ["a2"] });
        const c = r.ws.open({ cls: "gimp", caption: "c", activities: ["a2"] });
        const all = r.ws.open({ cls: "float", caption: "all", activities: [] });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        const sc = r.sm.stageOfWindow(c);
        check(!!sa && !!sb && !!sc, "windows on both activities adopted");
        eq(sa.ctx, ctx1 + "|a1", "activity 1 stage has its own ctx");
        eq(sb.ctx, ctx1 + "|a2", "activity 2 stage has its own ctx");
        eq(sc.ctx, ctx1 + "|a2", "both activity 2 windows share that ctx");
        eq(r.sm.stageOfWindow(all), null, "window on all activities is left alone");
        eq(r.sm.active.get(ctx1 + "|a1"), sa.id, "activity 1 active stage shown");
        eq(r.sm.active.get(ctx1 + "|a2"), sc.id, "activity 2 active stage set separately");
        check(!a.minimized && !c.minimized && b.minimized, "each activity keeps its own visible stage");
        eq(r.sm.stripStages("DP-1").length, 0, "activity 1 strip shows no other stage");

        // Switch to activity 2: the strip must list activity 2's other stage.
        r.ws.currentActivity = "a2";
        r.ws.currentActivityChanged.emit();
        r.flush();
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "activity 2 strip lists its other stage");
        eq(strip[0].id, sb.id, "the tile is activity 2's hidden stage");
        eq(strip[0].count, 1, "tile holds its window");

        // Switching back shows activity 1's view.
        r.ws.currentActivity = "a1";
        r.ws.currentActivityChanged.emit();
        r.flush();
        eq(r.sm.stripStages("DP-1").length, 0, "activity 1 strip back to its own stages");
        r.close();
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
        const r = makeRig({ HidingStrategy: 1, NewWindowPolicy: 0 });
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

        const c = r.ws.add({ cls: "gimp" });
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

    // --- minimizing a window sends it back to the KStage strip -------------

    function t_minimize_stage_to_strip() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        eq(r.sm.active.get(ctx1), sb.id, "b shown");

        // The user minimizes the window that is on screen.
        b.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "next stage takes over");
        check(!a.minimized && b.minimized, "next stage visible, minimized window hidden");
        eq(r.ws.activeWindow, a, "focus follows to the next stage");
        check(!r.sm.hider.isHidden(b), "user-minimized window is not tracked as ours");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "the minimized stage is the only tile");
        eq(strip[0].id, sb.id, "minimized stage sits in the strip");
        eq(strip[0].count, 1, "stage keeps its window");

        // Picking that thumbnail brings the window back.
        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "picked stage active");
        check(!b.minimized && a.minimized, "restored from the strip, other stage hidden");
        eq(r.ws.activeWindow, b, "focus on restored window");
        r.close();
    }

    function t_minimize_then_taskbar_restore() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        r.sm.switchTo(sa.id); // a on screen, b hidden by us
        r.flush();

        a.minimized = true; // the user minimizes the shown window
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "a hidden stage comes back when the shown one is minimized");
        check(!b.minimized && a.minimized, "b restored, a minimized");
        eq(r.ws.activeWindow, b, "focus on b");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1);
        eq(strip[0].id, sa.id, "minimized a in the strip");
        check(!r.sm.hider.isHidden(a), "a is not tracked by the hider");

        // Restoring a from the taskbar is a request for its stage.
        a.minimized = false;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "restoring from the taskbar switches to a's stage");
        check(!a.minimized && b.minimized, "a visible, b hidden again");
        eq(r.ws.activeWindow, a, "a focused");
        eq(r.sm.stripStages("DP-1")[0].id, sb.id, "b now in the strip");
        r.close();
    }

    function t_minimize_autoswitch_off() {
        const r = makeRig({ AutoSwitchOnFocus: false });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        r.sm.switchTo(sa.id);
        r.flush();

        a.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "minimizing still falls through to the next stage with auto-switch off");
        check(!b.minimized && a.minimized, "b visible again");

        // Restoring a from the taskbar with auto-switch off: it shows on top
        // without changing which stage is active.
        a.minimized = false;
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "active stage unchanged when auto-switch is off");
        check(!a.minimized && !b.minimized, "restored window is visible on top");
        eq(r.sm.stripStages("DP-1")[0].id, sa.id, "its stage is still listed");

        // Minimizing a window of a stage that is not the active one leaves the
        // active stage alone and keeps it in the strip.
        a.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "minimizing an unfocused stage's window does not switch");
        eq(r.sm.stageOfWindow(a).id, sa.id, "the window stays in its stage");
        check(a.minimized, "it stays minimized");
        r.close();
    }

    function t_minimize_window_splits() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        r.sm.addActiveToPrevious(); // b joins a's stage; b stays focused
        r.flush();
        const st = r.sm.stageOfWindow(a);
        eq(st.members.length, 2, "grouped stage holds both windows");
        eq(r.ws.activeWindow, b, "grouped window focused");

        // Minimizing one window of a multi-window stage sends just that window
        // to the strip as a stage of its own; the rest stays on screen.
        b.minimized = true;
        r.flush();
        const sb = r.sm.stageOfWindow(b);
        check(sb !== st, "minimized window gets its own stage");
        eq(sb.members.length, 1, "split stage holds just the minimized window");
        eq(sb.ctx, ctx1, "split stage lives in the same ctx");
        eq(st.members.length, 1, "original stage keeps the other window");
        eq(r.sm.active.get(ctx1), st.id, "remaining stage stays active");
        check(!a.minimized && b.minimized, "a visible, b minimized");
        eq(r.ws.activeWindow, a, "focus moves to the remaining window");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1);
        eq(strip[0].id, sb.id, "split-off window is in the strip");

        const aff = r.sm.exportAffinity();
        eq(aff.kate, aff.firefox, "grouping affinity is untouched");

        // A new window of the grouped app still joins the original stage.
        const c = r.ws.add({ cls: "kate" });
        r.flush();
        eq(r.sm.stageOfWindow(c).id, st.id, "new window joins the grouped stage");
        check(!c.minimized && !a.minimized, "new window and a visible");

        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "split-off stage picked");
        check(!b.minimized && a.minimized && c.minimized, "b restored, a and c hidden");
        r.close();
    }

    // Sequentially minimized windows of the same application share one parked
    // tile instead of each getting its own.
    function t_minimize_same_app_group_in_strip() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const f3 = r.ws.open({ cls: "org.kde.dolphin", caption: "three" });
        r.ws.setActive(f3);
        r.sm.start();
        r.flush();
        const st = r.sm.stageOfWindow(f1);
        eq(r.sm.stages.size, 1, "all three dolphins grouped into one stage");
        eq(st.members.length, 3, "stage holds all three dolphins");

        // Minimize them one by one: they should share a single parked tile.
        f1.minimized = true;
        r.flush();
        const s1 = r.sm.stageOfWindow(f1);
        check(!!s1.detached, "first minimized dolphin is parked");
        eq(s1.members.length, 1, "first dolphin alone in its tile");
        eq(r.sm.active.get(ctx1), r.sm.stageOfWindow(f2).id, "another dolphin stays shown");

        f2.minimized = true;
        r.flush();
        const s2 = r.sm.stageOfWindow(f2);
        check(!!s2.detached, "second minimized dolphin is parked");
        eq(s2.id, s1.id, "second dolphin joins the first dolphin's tile");
        eq(s2.members.length, 2, "tile holds both dolphins");

        f3.minimized = true;
        r.flush();
        const s3 = r.sm.stageOfWindow(f3);
        check(!!s3.detached, "third minimized dolphin is parked");
        eq(s3.id, s1.id, "third dolphin joins the same tile");
        eq(s3.members.length, 3, "tile holds all three dolphins");

        // Exactly one tile in the strip, no stage shown.
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "only one tile in the strip");
        eq(strip[0].id, s1.id, "the single tile is the dolphin group");
        eq(strip[0].count, 3, "badge shows 3 windows");
        check(!r.sm.active.has(ctx1), "no stage is shown");
        check(f1.minimized && f2.minimized && f3.minimized, "all dolphins minimized");
        r.close();
    }

    // A window dragged into another application's session and then minimized is
    // parked in its own detached stage; restoring it should regroup it with its
    // application's other windows instead of leaving it alone.
    function t_minimize_restored_regroups_with_app() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const b = r.ws.open({ cls: "firefox", caption: "Firefox" });
        r.ws.setActive(f2);
        r.sm.start();
        r.flush();
        const sf = r.sm.stageOfWindow(f1);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "Dolphins grouped, Firefox separate");
        eq(r.sm.stageOfWindow(f2).id, sf.id, "both Dolphins in one stage");

        // Split the file manager out of its group, then switch to Firefox so
        // the file manager can be dragged into that session.
        check(r.sm.splitActive(), "splitActive splits the file manager out");
        r.flush();
        const s2 = r.sm.stageOfWindow(f2);
        check(s2.id !== sf.id, "file manager now has its own stage");
        eq(sf.members.length, 1, "Dolphin stage keeps the other window");
        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "Firefox stage is shown");

        check(r.sm.mergeIntoActive(s2.id), "drag the file manager into the browser session");
        r.flush();
        eq(r.sm.stageOfWindow(f2).id, sb.id, "file manager joined the Firefox stage");
        eq(sb.members.length, 2, "browser stage holds both windows");
        check(!f2.minimized, "file manager visible");

        // Minimizing the dragged file manager parks it in a detached stage.
        f2.minimized = true;
        r.flush();
        const parked = r.sm.stageOfWindow(f2);
        check(parked.id !== sb.id, "file manager split off from the browser stage");
        check(!!parked.detached, "parked stage is detached");
        eq(parked.members.length, 1, "file manager alone in its stage");
        check(f2.minimized, "file manager minimized");

        // Restoring it from the taskbar regroups it with the other Dolphin.
        f2.minimized = false;
        r.flush();
        eq(r.sm.stageOfWindow(f2).id, sf.id, "restored file manager rejoins its app's stage");
        eq(sf.members.length, 2, "Dolphin stage holds both windows again");
        check(!f2.minimized && !f1.minimized, "both Dolphins visible");
        eq(r.sm.active.get(ctx1), sf.id, "Dolphin stage is shown");
        check(b.minimized, "Firefox hidden while the Dolphin group shows");
        eq(r.sm.stages.size, 2, "parked stage removed, two stages remain");
        r.close();
    }

    function t_minimize_last_stage() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);

        a.minimized = true; // user minimizes the only window
        r.flush();
        check(!r.sm.active.has(ctx1), "no active stage when the only stage is minimized");
        check(a.minimized, "window stays minimized");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "the minimized stage is listed in the strip");
        eq(strip[0].id, sa.id, "it is the stage of the minimized window");
        eq(r.ws.activeWindow, null, "nothing focused");

        // Restoring it from the taskbar brings its stage back.
        a.minimized = false;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "restoring from the taskbar un-stashes the stage");
        check(!a.minimized, "window visible");
        eq(r.ws.activeWindow, a, "window focused");
        r.close();

        // Same state, but picked from the strip thumbnail.
        const r2 = makeRig();
        const b = r2.ws.open({ cls: "firefox" });
        r2.ws.setActive(b);
        r2.sm.start();
        r2.flush();
        const sb = r2.sm.stageOfWindow(b);
        b.minimized = true;
        r2.flush();
        r2.sm.switchTo(sb.id);
        r2.flush();
        eq(r2.sm.active.get(ctx1), sb.id, "picked from the strip");
        check(!b.minimized, "minimized window restored by picking its thumbnail");
        eq(r2.ws.activeWindow, b, "window focused");
        eq(r2.sm.stripStages("DP-1").length, 0, "strip empty again");
        r2.close();
    }

    function t_minimize_sequential() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);

        b.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "first minimize: a takes over");
        check(!a.minimized && b.minimized, "a visible, b minimized");

        // Minimizing the second app too must not pop the first one back up:
        // both sit in the strip and the desktop stays empty.
        a.minimized = true;
        r.flush();
        check(!r.sm.active.has(ctx1), "second minimize: desktop stays empty");
        check(a.minimized && b.minimized, "both windows stay minimized");
        let strip = r.sm.stripStages("DP-1");
        eq(strip.length, 2, "both minimized stages in the strip");
        eq(strip[0].id, sa.id, "most recently minimized stage on top");
        eq(strip[1].id, sb.id, "earlier minimized stage second");

        // Picking the older one restores only it.
        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "picked stage active");
        check(!b.minimized && a.minimized, "picked stage restored, other stays minimized");
        strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1);
        eq(strip[0].id, sa.id, "a remains in the strip");
        r.close();
    }

    function t_minimize_shutdown() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        b.minimized = true; // user minimizes b; a is restored and shown
        r.flush();
        check(!a.minimized && b.minimized, "a visible, b minimized by the user");
        r.detach();
        r.sm.shutdown();
        r.flush();
        check(!a.minimized, "windows we hid are restored on shutdown");
        check(b.minimized, "a window the user minimized stays minimized on shutdown");
    }

    function t_minimize_floating() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate" });
        r.ws.setActive(a);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const helper = r.ws.add({ cls: "1password", resizeable: false, maximizable: false });
        r.ws.setActive(a);
        r.flush();
        helper.minimized = true; // minimizing a floating window is not our business
        r.flush();
        eq(r.sm.stages.size, 1, "still one stage");
        eq(r.sm.active.get(ctx1), sa.id, "active stage unchanged");
        check(!a.minimized, "shown window untouched");
        eq(r.sm.stripStages("DP-1").length, 0, "no tile for the floating window");
        r.close();
    }

    function t_minimize_hidden_desktop() {
        const r = makeRig({ HidingStrategy: 1 });
        const a = r.ws.open({ cls: "kate" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a), sb = r.sm.stageOfWindow(b);
        const hidden = r.sm.platform.findHiddenDesktop();
        check(!!hidden && a.desktops[0] === hidden, "a parked on hidden desktop");

        b.minimized = true; // user minimizes the shown window
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "next stage takes over on hidden-desktop strategy");
        check(!a.minimized, "desktop strategy never minimizes");
        check(a.desktops[0] === r.ws.desktops[0], "a is back on the normal desktop");
        check(b.minimized, "b stays minimized");
        check(b.desktops[0] === hidden, "b's window is parked on the hidden desktop");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1);
        eq(strip[0].id, sb.id, "minimized stage in the strip");

        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "picked stage active");
        check(!b.minimized, "b restored from the strip");
        check(b.desktops[0] === r.ws.desktops[0], "b back on the normal desktop");
        check(a.desktops[0] === hidden, "a parked again");
        r.close();
    }

    // --- dragging a strip thumbnail onto the shown stage ---------------------

    function t_merge_shows_dragged() {
        const r = makeRig();
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        const c = r.ws.open({ cls: "gimp", caption: "c" });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        const sc = r.sm.stageOfWindow(c);
        eq(r.sm.active.get(ctx1), sc.id, "c shown");
        check(a.minimized && b.minimized && !c.minimized, "strip stages hidden, shown stage visible");

        // Drag b's thumbnail onto the shown stage (c). The dragged window must
        // appear at once, focused and above the window that had focus, not
        // only after switching away and back.
        check(r.sm.mergeIntoActive(sb.id), "mergeIntoActive succeeds");
        r.flush();
        eq(r.sm.active.get(ctx1), sc.id, "shown stage stays active");
        eq(sc.members.length, 2, "dragged window joined the shown stage");
        eq(sc.members[0], r.sm.platform.id(b), "dragged window is the most recent member");
        check(!b.minimized && !c.minimized, "both windows visible right after the drop");
        check(!r.sm.hider.isHidden(b), "dragged window no longer tracked as hidden");
        eq(r.ws.activeWindow, b, "dragged window focused");
        check(r.ws.raised.lastIndexOf(b) > r.ws.raised.lastIndexOf(c),
            "dragged window raised above the previously focused window");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "only the untouched stage remains in the strip");
        eq(strip[0].id, sa.id, "kate still in the strip");
        r.close();
    }

    function t_merge_hand_minimized() {
        const r = makeRig({ NewWindowPolicy: 0 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);

        // The user minimizes the shown window: its stage parks in the strip
        // and a's stage takes over. b was not hidden by us.
        b.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "a shown after b is minimized");
        eq(r.sm.stripStages("DP-1")[0].id, sb.id, "b's stage in the strip");
        check(!r.sm.hider.isHidden(b), "b is minimized by the user, not by us");

        // Drag b's thumbnail onto a's shown stage: b must come back on screen
        // immediately, not stay minimized and vanish from the strip.
        check(r.sm.mergeIntoActive(sb.id), "mergeIntoActive succeeds");
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "a's stage stays active");
        eq(r.sm.stages.size, 1, "both windows share one stage");
        eq(sa.members.length, 2, "merged stage holds both windows");
        check(!a.minimized && !b.minimized, "hand-minimized dragged window is shown on the drop");
        eq(r.ws.activeWindow, b, "dragged window focused");
        eq(r.sm.stripStages("DP-1").length, 0, "stage left the strip");

        // Switching away and back keeps both windows on screen.
        const c = r.ws.add({ cls: "gimp", caption: "c" });
        r.flush();
        const sc = r.sm.stageOfWindow(c);
        eq(r.sm.active.get(ctx1), sc.id, "new window takes over");
        check(a.minimized && b.minimized, "old stage hidden while c is shown");
        r.sm.switchTo(sa.id);
        r.flush();
        check(!a.minimized && !b.minimized, "switching back shows both windows");
        eq(r.ws.activeWindow, b, "most recent member focused");
        check(c.minimized, "new window hidden again");
        r.close();
    }

    function t_merge_hand_minimized_desktop() {
        const r = makeRig({ HidingStrategy: 1 });
        const a = r.ws.open({ cls: "kate", caption: "a" });
        const b = r.ws.open({ cls: "firefox", caption: "b" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sa = r.sm.stageOfWindow(a);
        const sb = r.sm.stageOfWindow(b);
        const hidden = r.sm.platform.findHiddenDesktop();

        b.minimized = true;
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "a takes over");
        check(b.minimized && b.desktops[0] === hidden, "b minimized and parked on the hidden desktop");

        check(r.sm.mergeIntoActive(sb.id), "mergeIntoActive succeeds");
        r.flush();
        eq(r.sm.active.get(ctx1), sa.id, "a's stage stays active");
        check(!a.minimized && !b.minimized, "both windows visible");
        check(b.desktops[0] === r.ws.desktops[0], "b back on the normal desktop");
        eq(r.ws.activeWindow, b, "dragged window focused");
        r.close();
    }

    // Dragging a grouped tile transfers only the front window, not the whole
    // stack: the rest of the stack stays in its own stage.
    function t_merge_drag_single_window() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const f3 = r.ws.open({ cls: "org.kde.dolphin", caption: "three" });
        const b = r.ws.open({ cls: "firefox", caption: "Firefox" });
        r.ws.setActive(f3);
        r.sm.start();
        r.flush();
        const sf = r.sm.stageOfWindow(f1);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "three dolphins grouped, firefox separate");
        eq(sf.members.length, 3, "dolphin stage holds all three");
        eq(sf.members[0], r.sm.platform.id(f3), "front window is f3");

        // Switch to firefox so the dolphin tile can be dragged into it.
        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.active.get(ctx1), sb.id, "firefox stage is shown");

        // Drag the f1 card of the grouped tile onto the firefox stage: only
        // the selected window (f1) should transfer; the other two dolphins
        // stay in their stage.
        check(r.sm.mergeIntoActive(sf.id, f1), "mergeIntoActive with selected window succeeds");
        r.flush();
        eq(r.sm.stageOfWindow(f1).id, sb.id, "selected dolphin joined the firefox stage");
        eq(sb.members.length, 2, "firefox stage holds firefox plus one dolphin");
        eq(sb.members[0], r.sm.platform.id(f1), "dragged window is front of target");
        check(!f1.minimized, "dragged dolphin visible");
        eq(r.sm.stageOfWindow(f3).id, sf.id, "unselected dolphins stay in their stage");
        eq(r.sm.stageOfWindow(f2).id, sf.id, "unselected dolphins stay in their stage");
        eq(sf.members.length, 2, "dolphin stage keeps the remaining two windows");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "only the remaining dolphin tile is in the strip");
        eq(strip[0].id, sf.id, "strip tile is the dolphin stage");
        eq(strip[0].count, 2, "badge shows two remaining windows");
        r.close();
    }

    // A minimized (parked) tile can be dragged onto another stack tile to put
    // its window back into that stack, without switching the shown stage.
    function t_merge_parked_tile_into_group() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const f3 = r.ws.open({ cls: "org.kde.dolphin", caption: "three" });
        const code = r.ws.open({ cls: "code", caption: "Code" });
        r.ws.setActive(code);
        r.sm.start();
        r.flush();
        const sf = r.sm.stageOfWindow(f1);
        const sc = r.sm.stageOfWindow(code);
        eq(sf.members.length, 3, "three dolphins grouped into one stack");
        eq(r.sm.active.get(ctx1), sc.id, "code stage shown");

        // Add one dolphin to the shown code stage, then minimize it: it parks
        // in its own detached tile.
        check(r.sm.mergeIntoActive(sf.id, f3), "dolphin added to the code stage");
        r.flush();
        eq(r.sm.stageOfWindow(f3).id, sc.id, "dolphin joined code stage");
        f3.minimized = true;
        r.flush();
        const parked = r.sm.stageOfWindow(f3);
        check(!!parked.detached, "minimized dolphin parked in a detached tile");
        eq(parked.members.length, 1, "parked tile holds just the dolphin");
        eq(r.sm.active.get(ctx1), sc.id, "code stage stays shown");

        // Drag the parked tile back onto the remaining dolphin stack.
        check(r.sm.mergeIntoStage(parked.id, sf.id), "parked tile merged into dolphin stack");
        r.flush();
        eq(r.sm.stageOfWindow(f3).id, sf.id, "dolphin rejoined the dolphin stack");
        eq(sf.members.length, 3, "dolphin stack holds all three again");
        eq(r.sm.active.get(ctx1), sc.id, "shown stage did not change");
        eq(r.sm.stages.size, 2, "parked tile removed, two stages remain");
        check(f3.minimized, "regrouped dolphin stays minimized until the stack is shown");
        check(!r.sm.stages.has(parked.id), "old parked stage gone");
        r.close();
    }

    // Dragging one card of a stack onto another strip tile moves only that
    // selected window into the target tile's stage.
    function t_merge_stage_selected_window() {
        const r = makeRig();
        const k1 = r.ws.open({ cls: "kate", caption: "k1" });
        const k2 = r.ws.open({ cls: "kate", caption: "k2" });
        const k3 = r.ws.open({ cls: "kate", caption: "k3" });
        const ff = r.ws.open({ cls: "firefox", caption: "ff" });
        const code = r.ws.open({ cls: "code", caption: "Code" });
        r.ws.setActive(code);
        r.sm.start();
        r.flush();
        const sk = r.sm.stageOfWindow(k1);
        const sff = r.sm.stageOfWindow(ff);
        const sc = r.sm.stageOfWindow(code);
        eq(sk.members.length, 3, "three kates grouped in strip stack");

        check(r.sm.mergeIntoStage(sk.id, sff.id, k2), "selected kate merged into firefox tile");
        r.flush();
        eq(r.sm.stageOfWindow(k2).id, sff.id, "selected kate joined firefox stage");
        eq(sff.members.length, 2, "firefox stage holds firefox and one kate");
        eq(sk.members.length, 2, "kate stack keeps its other windows");
        eq(r.sm.active.get(ctx1), sc.id, "shown stage unchanged");
        check(!r.sm.mergeIntoStage(sk.id, sk.id, k1), "cannot merge a stage into itself");
        r.close();
    }

    // Dragging a card out of a stack onto empty strip space separates it into
    // its own tile.
    function t_separate_window_from_stack() {
        const r = makeRig();
        const k1 = r.ws.open({ cls: "kate", caption: "k1" });
        const k2 = r.ws.open({ cls: "kate", caption: "k2" });
        const k3 = r.ws.open({ cls: "kate", caption: "k3" });
        const code = r.ws.open({ cls: "code", caption: "Code" });
        r.ws.setActive(code);
        r.sm.start();
        r.flush();
        const sk = r.sm.stageOfWindow(k1);
        const sc = r.sm.stageOfWindow(code);
        eq(sk.members.length, 3, "three kates grouped in strip stack");

        check(r.sm.separateWindow(sk.id, k2), "separateWindow splits the selected kate out");
        r.flush();
        const ns = r.sm.stageOfWindow(k2);
        check(ns.id !== sk.id, "separated kate has its own stage");
        eq(ns.members.length, 1, "new stage holds just the separated kate");
        eq(ns.ctx, ctx1, "separated stage lives in the same ctx");
        eq(sk.members.length, 2, "old stack keeps the other two kates");
        eq(r.sm.active.get(ctx1), sc.id, "shown stage unchanged");
        eq(r.sm.stages.size, 3, "code stage plus two kate stages");
        check(!r.sm.separateWindow(ns.id, k2), "cannot separate a single-window stage");
        r.close();
    }

    // --- similar windows are grouped by application --------------------------

    function t_group_same_app() {
        // With NewWindowPolicy=0 a new same-app window still joins its app's
        // existing stage (with policy 1 it joins the current stage instead).
        const r = makeRig({ NewWindowPolicy: 0 });
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "Downloads — Dolphin" });
        const b = r.ws.open({ cls: "firefox", caption: "Firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sf = r.sm.stageOfWindow(f1);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "two apps, two stages");

        // A second file manager window joins the first one's stage instead of
        // taking over as a separate stage.
        const f2 = r.ws.add({ cls: "org.kde.dolphin", caption: "Home — Dolphin" });
        r.flush();
        eq(r.sm.stages.size, 2, "second window of the same app adds no stage");
        eq(r.sm.stageOfWindow(f2).id, sf.id, "second Dolphin joins the first Dolphin's stage");
        check(f1 !== f2, "distinct windows");
        eq(r.sm.active.get(ctx1), sf.id, "the grouped stage comes on screen");
        check(!f1.minimized && !f2.minimized && b.minimized, "both Dolphins visible, Firefox hidden");
        eq(r.ws.activeWindow, f2, "new Dolphin focused");
        eq(sf.members[0], r.sm.platform.id(f2), "new window is first in the group");

        // Show Firefox: the Dolphin group goes to the strip as one tile that
        // carries both windows (the hover split needs all of them).
        r.sm.switchTo(sb.id);
        r.flush();
        eq(r.sm.stripStages("DP-1").length, 1, "one grouped tile in the strip");
        const tile = r.sm.stripStages("DP-1")[0];
        eq(tile.id, sf.id, "tile is the Dolphin stage");
        eq(tile.count, 2, "badge count is 2 windows");
        eq(tile.windows.length, 2, "tile exposes both windows for the hover split");
        check(tile.windows[0] === f2 && tile.windows[1] === f1, "windows ordered most recent first");
        eq(tile.title, "Home — Dolphin", "title comes from the front window");
        check(f1.minimized && f2.minimized && !b.minimized, "Dolphin group hidden, Firefox shown");

        // Picking the older Dolphin card in the split tile switches to the
        // stage and focuses that particular window.
        check(r.sm.switchToWindow(sf.id, f1), "switchToWindow succeeds");
        r.flush();
        eq(r.sm.active.get(ctx1), sf.id, "Dolphin stage active");
        check(!f1.minimized && !f2.minimized && b.minimized, "both Dolphins visible, Firefox hidden");
        eq(r.ws.activeWindow, f1, "the picked Dolphin is focused");
        eq(sf.members[0], r.sm.platform.id(f1), "picked window becomes first in the group");
        const rest = r.sm.stripStages("DP-1");
        eq(rest.length, 1, "Firefox is the only stage left in the strip");
        eq(rest[0].id, sb.id, "Firefox tile is in the strip");

        // Picking a window that is not in the given stage falls back to the stage.
        r.sm.switchTo(sb.id);
        r.flush();
        check(r.sm.switchToWindow(sf.id, b), "switchToWindow with a foreign window");
        r.flush();
        eq(r.sm.active.get(ctx1), sf.id, "falls back to showing the stage");
        eq(r.ws.activeWindow, f1, "most recent window of the stage focused");
        r.close();
    }

    function t_group_same_app_startup() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(f1);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 2, "two Dolphin windows already open become one group");
        eq(r.sm.stageOfWindow(f2).id, r.sm.stageOfWindow(f1).id, "both in the same stage");
        check(!f1.minimized && !f2.minimized && b.minimized, "shown Dolphin stage includes both windows");
        eq(r.ws.activeWindow, f1, "focused window stays focused");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 1, "Firefox sits in the strip");
        eq(strip[0].id, r.sm.stageOfWindow(b).id);
        r.close();
    }

    function t_group_same_app_disabled() {
        const r = makeRig({ GroupByClass: false, NewWindowPolicy: 0 });
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        const sf1 = r.sm.stageOfWindow(f1);
        eq(r.sm.stages.size, 2, "two stages with grouping off");

        const f2 = r.ws.add({ cls: "org.kde.dolphin", caption: "two" });
        r.flush();
        eq(r.sm.stages.size, 3, "second Dolphin gets its own stage when grouping is off");
        const sf2 = r.sm.stageOfWindow(f2);
        check(sf2.id !== sf1.id, "separate stages");
        eq(r.sm.active.get(ctx1), sf2.id, "new window's stage takes over");
        check(!f2.minimized && f1.minimized && b.minimized, "only the new Dolphin visible");
        const strip = r.sm.stripStages("DP-1");
        eq(strip.length, 2, "both old stages are separate tiles in the strip");
        check(strip.some(s => s.id === sf1.id) && strip.some(s => s.id === r.sm.stageOfWindow(b).id),
            "each window has its own tile");
        r.close();
    }

    function t_group_same_app_split_and_detached() {
        const r = makeRig();
        const f1 = r.ws.open({ cls: "org.kde.dolphin", caption: "one" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin", caption: "two" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(f2);
        r.sm.start();
        r.flush();
        const sf = r.sm.stageOfWindow(f1);
        const sb = r.sm.stageOfWindow(b);
        eq(r.sm.stages.size, 2, "Dolphins grouped at startup");

        // Split Active Window still splits one window out of the group.
        check(r.sm.splitActive(), "splitActive splits the focused Dolphin out");
        r.flush();
        const split = r.sm.stageOfWindow(f2);
        check(split.id !== sf.id, "second Dolphin now has its own stage");
        eq(sf.members.length, 1, "old stage keeps the first Dolphin");
        eq(r.sm.active.get(ctx1), sf.id, "old Dolphin stage stays shown");

        // A third Dolphin joins the most recent Dolphin stage instead of
        // creating a third Dolphin stage.
        const f3 = r.ws.add({ cls: "org.kde.dolphin", caption: "three" });
        r.flush();
        eq(sf.id, r.sm.stageOfWindow(f3).id, "third Dolphin joined the most recent Dolphin stage");
        eq(sf.members.length, 2, "that stage now holds two Dolphins");
        eq(r.sm.stages.size, 3, "three stages in total (two Dolphin stages + Firefox)");

        // Minimizing a grouped window by hand parks it alone in the strip;
        // a later Dolphin window must not be pulled into that parked stage.
        check(sf.members.indexOf(r.sm.platform.id(f3)) >= 0, "f3 is in the shown Dolphin stage");
        f3.minimized = true;
        r.flush();
        const parked = r.sm.stageOfWindow(f3);
        eq(parked.members.length, 1, "hand-minimized Dolphin parked alone");
        check(!!parked.detached, "its stage is detached");
        check(split.id !== parked.id, "parked is a fresh stage, not the split one");
        const f4 = r.ws.add({ cls: "org.kde.dolphin", caption: "four" });
        r.flush();
        const sf4 = r.sm.stageOfWindow(f4);
        check(sf4.id !== parked.id, "new Dolphin does not join the parked minimized stage");
        check(sf4.id === split.id || sf4.id === sf.id, "it joins a non-parked Dolphin stage");
        check(!f4.minimized, "new Dolphin visible");
        check(f3.minimized, "parked Dolphin stays minimized");
        check(r.sm.stripStages("DP-1").some(s => s.id === parked.id), "parked Dolphin still in the strip");
        r.close();
    }

    function t_group_same_app_desktop() {
        const r = makeRig({ HidingStrategy: 1 });
        const f1 = r.ws.open({ cls: "org.kde.dolphin" });
        const f2 = r.ws.open({ cls: "org.kde.dolphin" });
        const b = r.ws.open({ cls: "firefox" });
        r.ws.setActive(b);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 2, "grouped on desktop strategy");
        const sf = r.sm.stageOfWindow(f1);
        eq(r.sm.stageOfWindow(f2).id, sf.id, "both Dolphins one stage");
        check(f1.desktops[0] === f2.desktops[0] && f1.desktops[0].name === Core.HIDDEN_DESKTOP_NAME,
            "group parked together on hidden desktop");
        r.sm.switchToWindow(sf.id, f1);
        r.flush();
        check(f1.desktops[0] === r.ws.desktops[0] && f2.desktops[0] === r.ws.desktops[0],
            "picking one Dolphin restores the whole group");
        check(!f1.minimized && !f2.minimized, "both Dolphins visible");
        eq(r.ws.activeWindow, f1, "picked Dolphin focused");
        r.close();
    }

    function t_group_same_app_move() {
        const r = makeRig();
        const a = r.ws.open({ cls: "org.kde.dolphin", caption: "a", output: r.ws.screens[0] });
        const b = r.ws.open({ cls: "firefox", caption: "b", output: r.ws.screens[0] });
        const c = r.ws.open({ cls: "org.kde.dolphin", caption: "c", output: r.ws.screens[1] });
        r.ws.setActive(c);
        r.sm.start();
        r.flush();
        eq(r.sm.stages.size, 3, "Dolphins on different outputs start separate");
        const sa = r.sm.stageOfWindow(a);
        const sc = r.sm.stageOfWindow(c);
        check(sa.id !== sc.id, "different contexts");

        c.output = r.ws.screens[0];
        c.outputChanged.emit();
        r.flush();
        eq(r.sm.stages.size, 2, "moved Dolphin joins the Dolphin stage on that output");
        eq(r.sm.stageOfWindow(c).id, sa.id, "same stage as the first Dolphin");
        check(!c.minimized && !a.minimized && b.minimized, "Dolphin group shown, Firefox hidden");
        eq(r.ws.activeWindow, c, "moved window stays active");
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
            ["new window joins current stage", t_new_window_join_current],
            ["focus auto-switch & restore", t_focus_autoswitch_and_restore],
            ["auto-switch off", t_autoswitch_off],
            ["grouping", t_grouping],
            ["persisted groups", t_persisted_groups],
            ["strip cap", t_strip_cap],
            ["stash on desktop click", t_stash_desktop],
            ["clearance", t_clearance],
            ["stage layout cascade", t_stage_layout_cascade],
            ["stage layout cascade new windows", t_stage_layout_cascade_new_windows],
            ["stage layout cascade switch", t_stage_layout_cascade_switch],
            ["cascade still works with center setting", t_cascade_still_works_with_center_setting],
            ["stage layout cascade moved window", t_stage_layout_cascade_moved_window],
            ["tiling layout rects", t_tiling_layout_rects],
            ["tiling single window centered", t_tiling_single_window_centered],
            ["tiling avoids strip", t_tiling_avoids_strip],
            ["multiwindow stage tile visibility", t_multiwindow_stage_tile_visibility],
            ["tiling only current stage", t_tiling_only_current_stage],
            ["tiling select preset and untile", t_tiling_select_preset_and_untile],
            ["tiling snap drag and rearrange", t_tiling_snap_drag_and_rearrange],
            ["tiling custom reorder persist", t_tiling_custom_reorder_persist],
            ["tiling rename delete custom", t_tiling_rename_delete_custom],
            ["desktop click behind strip", t_desktop_click_behind_strip],
            ["new window current stage over class", t_new_window_current_stage_over_class],
            ["untile restores original sizes", t_untile_restores_original_sizes],
            ["new window minimized mode no grouping", t_new_window_minimized_mode_no_grouping],
            ["strip list metrics", t_strip_list_metrics],
            ["stage layout tile", t_stage_layout_tile],
            ["new window opens away from strip", t_new_window_opens_away_from_strip],
            ["tiling auto-adjust resize", t_tiling_auto_adjust_resize],
            ["tiling gutters drag", t_tiling_gutters_drag],
            ["new window late placement", t_new_window_late_placement],
            ["tiling strip gap setting", t_tiling_strip_gap_setting],
            ["stage layout keep default", t_stage_layout_keep_default],
            ["stage layout on merge", t_stage_layout_on_merge],
            ["stage layout skips maximized", t_stage_layout_skips_maximized],
            ["stage layout new windows", t_stage_layout_new_windows],
            ["stage layout hidden stage", t_stage_layout_hidden_stage],
            ["strip cover", t_strip_cover],
            ["floating windows", t_floating_windows],
            ["transients", t_transients],
            ["remove", t_remove],
            ["desktops", t_desktops],
            ["activities", t_activities],
            ["multi output", t_multi_output],
            ["shutdown", t_shutdown],
            ["hidden desktop strategy", t_hidden_desktop_strategy],
            ["hidden desktop rescue", t_hidden_desktop_rescue],
            ["hidden desktop cleanup", t_hidden_desktop_cleanup],
            ["hidden desktop grouping", t_hidden_desktop_grouping],
            ["minimize stage to strip", t_minimize_stage_to_strip],
            ["minimize then taskbar restore", t_minimize_then_taskbar_restore],
            ["minimize with auto-switch off", t_minimize_autoswitch_off],
            ["minimize splits a window off", t_minimize_window_splits],
            ["minimize same-app windows share a parked tile", t_minimize_same_app_group_in_strip],
            ["minimize restored regroups with app", t_minimize_restored_regroups_with_app],
            ["minimize the last stage", t_minimize_last_stage],
            ["minimize stages sequentially", t_minimize_sequential],
            ["minimize then shutdown", t_minimize_shutdown],
            ["minimize floating window", t_minimize_floating],
            ["minimize on hidden-desktop strategy", t_minimize_hidden_desktop],
            ["merge shows dragged window", t_merge_shows_dragged],
            ["merge restores hand-minimized window", t_merge_hand_minimized],
            ["merge restores hand-minimized window (desktop strategy)", t_merge_hand_minimized_desktop],
            ["merge drags single window from stack", t_merge_drag_single_window],
            ["merge parked tile into group stack", t_merge_parked_tile_into_group],
            ["merge moves selected window between tiles", t_merge_stage_selected_window],
            ["separate window out of stack", t_separate_window_from_stack],
            ["group same app", t_group_same_app],
            ["group same app at startup", t_group_same_app_startup],
            ["group same app disabled", t_group_same_app_disabled],
            ["group same app split and detached", t_group_same_app_split_and_detached],
            ["group same app on hidden-desktop strategy", t_group_same_app_desktop],
            ["group same app after moving outputs", t_group_same_app_move],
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
