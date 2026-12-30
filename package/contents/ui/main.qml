// SPDX-License-Identifier: MIT
//
// KStage — macOS-style Stage Manager for KDE Plasma 6 (KWin 6, Wayland) — entry point.
//
// All window/stage logic lives in ../code/stagecore.mjs. This file reads the
// configuration, wires the manager to KWin, registers shortcuts and creates one
// strip window per output.

import QtQuick
import QtCore
import org.kde.kwin
import "../code/stagecore.mjs" as StageCore

Item {
    id: root

    property var manager: null
    property var detach: null

    // Bumped whenever the stage model changes; strips refresh on it.
    property int revision: 0
    // Bumped on window geometry changes only (the strip overlap check uses it).
    property int geomRevision: 0
    property bool stripVisible: true

    readonly property var cfg: StageCore.normalizeConfig({
        StripWidth: KWin.readConfig("StripWidth", 180),
        MaxVisibleStages: KWin.readConfig("MaxVisibleStages", 6),
        HidingStrategy: KWin.readConfig("HidingStrategy", 0),
        AutoSwitchOnFocus: KWin.readConfig("AutoSwitchOnFocus", true),
        MaximizedPolicy: KWin.readConfig("MaximizedPolicy", 2),
        KeepWindowsClear: KWin.readConfig("KeepWindowsClear", true),
        GroupByClass: KWin.readConfig("GroupByClass", true),
        FloatFixedSizeWindows: KWin.readConfig("FloatFixedSizeWindows", true),
        PersistGroups: KWin.readConfig("PersistGroups", false),
        ShowStripOnStart: KWin.readConfig("ShowStripOnStart", true),
        StripPosition: KWin.readConfig("StripPosition", 0),
        TileRotation: KWin.readConfig("TileRotation", 25),
        TileShadow: KWin.readConfig("TileShadow", 0),
        WindowCountStyle: KWin.readConfig("WindowCountStyle", 0),
        NewWindowPolicy: KWin.readConfig("NewWindowPolicy", 1),
    })

    // Cross-session memory of grouped app classes. KWin scripts can read their
    // config but not write it, so this goes to a file of our own via
    // QtCore.Settings (needs Qt >= 6.5 for `location`).
    Settings {
        id: store
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/kstagerc"
        category: "Groups"
        property string affinity: "{}"
    }

    function loadAffinity() {
        if (!cfg.persistGroups)
            return null;
        try {
            return JSON.parse(store.affinity);
        } catch (e) {
            return null;
        }
    }

    function saveAffinity() {
        if (!cfg.persistGroups || !manager)
            return;
        store.affinity = JSON.stringify(manager.exportAffinity());
        store.sync();
    }

    function activeOutputName() {
        return Workspace.activeScreen ? String(Workspace.activeScreen.name) : "";
    }

    Component.onCompleted: {
        stripVisible = cfg.stripVisible;
        const platform = StageCore.createKWinPlatform({
            workspace: Workspace,
            kwin: KWin,
            rect: Qt.rect,
            defer: fn => Qt.callLater(fn),
            log: msg => console.info(msg),
        });
        const sm = new StageCore.StageManager(platform, cfg, loadAffinity());
        sm.onChanged(what => {
            if (what === "geometry") {
                root.geomRevision++;
                return;
            }
            root.revision++;
            if (what === "affinity")
                root.saveAffinity();
        });
        detach = StageCore.attachToWorkspace(sm, Workspace);
        manager = sm;
        sm.start();
        console.info("[kstage] started: v" + StageCore.VERSION + ", strategy=" + cfg.strategy + ", stages=" + sm.stages.size);
    }

    // KWin destroys the QML root when the script is unloaded (disabled in
    // System Settings, removed, or reconfigured), which restores every window.
    // A KWin crash skips this; the hidden-desktop strategy rescues stranded
    // windows on next start (see hider.cleanupStale).
    Component.onDestruction: {
        if (detach)
            detach();
        if (manager)
            manager.shutdown();
        console.info("[kstage] stopped");
    }

    // ShortcutHandler is the declarative-script counterpart of the imperative
    // registerShortcut(); both show up under System Settings > Shortcuts > KWin.
    ShortcutHandler {
        name: "KStage: Previous Stage"
        text: "KStage: Switch to the previous stage"
        sequence: "Meta+Alt+Tab"
        onActivated: if (root.manager) root.manager.switchToPrevious(root.activeOutputName())
    }
    ShortcutHandler {
        name: "KStage: Next Stage"
        text: "KStage: Cycle through the stages"
        sequence: "Meta+Alt+Shift+Tab"
        onActivated: if (root.manager) root.manager.cycleStages(root.activeOutputName())
    }
    ShortcutHandler {
        name: "KStage: Add Window to Previous Stage"
        text: "KStage: Add active window to the previous stage and show it"
        sequence: "Meta+Alt+G"
        onActivated: if (root.manager) root.manager.addActiveToPrevious()
    }
    ShortcutHandler {
        name: "KStage: Split Active Window"
        text: "KStage: Move active window into a stage of its own"
        sequence: "Meta+Alt+U"
        onActivated: if (root.manager) root.manager.splitActive()
    }
    ShortcutHandler {
        name: "KStage: Toggle Strip"
        text: "KStage: Show/hide the stage strip"
        sequence: "Meta+Alt+S"
        onActivated: {
            root.stripVisible = !root.stripVisible;
            if (root.manager)
                root.manager.setStripVisible(root.stripVisible);
        }
    }

    Instantiator {
        model: Workspace.screens
        delegate: Strip {
            required property var modelData
            output: modelData
            manager: root.manager
            revision: root.revision
            geomRevision: root.geomRevision
            stripWidth: root.cfg.stripWidth
            stripEnabled: root.stripVisible
            stripOnRight: root.cfg.stripOnRight
            tileRotation: root.cfg.tileRotation
            tileShadow: root.cfg.tileShadow
            compactCountLabel: root.cfg.compactCountLabel
        }
    }
}
