// SPDX-License-Identifier: MIT
//
// The left-edge stage strip for one output.
//
// The window spans the strip column for the full usable height of the output.
// While a window of the shown stage covers that column, the strip slides away
// and leaves a thin handle at the screen edge; hovering the handle peeks it
// back in. While a thumbnail is dragged the same window temporarily covers the
// whole output, so the drag can reach the drop zone over the shown stage.

import QtQuick
// Qualified on purpose: since KWin 6.8, org.kde.kwin exports its own
// (uncreatable) `Window` type, which shadows QtQuick's when imported later.
import QtQuick.Window as QW
import org.kde.kwin
import org.kde.kirigami as Kirigami
import "../code/stagecore.mjs" as StageCore

QW.Window {
    id: strip

    property var output: null
    property var manager: null
    // Bumped by main.qml whenever the stage model changes.
    property int revision: 0
    // Bumped on window moves/resizes; only the overlap check needs it.
    property int geomRevision: 0
    property int stripWidth: 180
    property bool stripEnabled: true
    // Side of the output the strip sits on, and the tilt/shadow/label style.
    property bool stripOnRight: false
    property int tileRotation: 0
    property int tileShadow: 0
    property bool compactCountLabel: false

    // Snapshots refreshed from the manager by refresh(). They are plain
    // properties rather than live bindings so QML doesn't complain about
    // binding to non-notifyable `var` properties.
    property var stages: []
    property rect area: Qt.rect(0, 0, 0, 0)
    property int cover: 0
    property bool fullscreenBelow: false
    property real aspect: 0.6

    // Tiling-layout panel state, snapshots from the manager.
    property var tilingLayouts: []
    property string tilingLayoutId: ""
    property bool tilingActive: false
    property var activeTilingLayout: null
    property bool activeStageExists: false
    property bool tilingTileVisible: false
    property bool tilingTileHovered: false
    property bool tilingPanelHovered: false
    property bool tilingPanelOpen: false
    property var snapPreview: null

    readonly property int pad: StageCore.STRIP_PADDING
    // Vertical gap between strip entries/cards (original strip padding).
    readonly property int stageGap: pad
    // Scroll indicator: original 3 px thickness, placed a quarter of the old
    // 9 px tile-to-scrollbar gap away from the tile column.
    readonly property real scrollIndicatorWidth: 3
    readonly property real scrollIndicatorGap: (pad - 5) / 4
    readonly property int handleWidth: 2
    readonly property int duration: 260
    readonly property int panelGap: 8
    readonly property int panelWidth: 260

    // A fullscreen window on the shown stage hides the strip just like a window
    // covering its column: it slides out to the 2px handle and peeks back on
    // hover, so stages stay reachable.
    readonly property bool overlapped: cover !== 0 || fullscreenBelow
    readonly property bool popupAbove: cover === 2
    readonly property bool hasContent: stripEnabled
        && (stages.length > 0 || (activeStageExists && tilingTileVisible))
    readonly property bool snapActive: snapPreview !== null
    readonly property real tileWidth: stripWidth - 2 * pad
    // Height of a collapsed tile (keep in sync with StageTile).
    readonly property real collapsedTileHeight: Math.round(tileWidth * aspect) + 12
    // Vertical position of the list computed from the collapsed tiles only,
    // so expanding a grouped tile on hover does not move it out from under the
    // pointer (tiles below it slide down instead). The Tiling layouts tile is
    // the first entry while any multi-window stage exists; when the stages no
    // longer fit, the list starts at the top and scrolls instead of overflowing
    // the output.
    readonly property var listMetrics: StageCore.stripListMetrics(
        stages.length, height, collapsedTileHeight, stageGap, pad, tilingTileVisible)
    readonly property real listTop: listMetrics.tileY

    // True whenever the stage delegates overflow the viewport, including while
    // a grouped stack is fanned out; scrolling is not tied to expansion.
    readonly property bool stageScrollable: !!stageList
        && stageList.contentHeight > stageList.height + 0.5

    function clampStageScroll() {
        if (!stageList)
            return;
        const maxY = Math.max(0, stageList.contentHeight - stageList.height);
        if (stageList.contentY > maxY)
            stageList.contentY = maxY;
        else if (stageList.contentY < 0)
            stageList.contentY = 0;
    }

    // Clamp and apply a scroll offset (positive moves content down).
    function scrollStages(dy) {
        if (!stageList)
            return;
        const maxY = Math.max(0, stageList.contentHeight - stageList.height);
        stageList.contentY = Math.max(0, Math.min(maxY, stageList.contentY + dy));
    }
    onListMetricsChanged: clampStageScroll()

    // --- state refresh -----------------------------------------------------
    function refresh() {
        if (!output)
            return;
        const name = String(output.name);
        let a;
        try {
            a = Workspace.clientArea(KWin.MaximizeArea, output, Workspace.currentDesktop);
        } catch (e) {
            a = output.geometry;
        }
        area = Qt.rect(a.x, a.y, a.width, a.height);
        aspect = output.geometry.height / Math.max(1, output.geometry.width);
        stages = manager ? manager.stripStages(name) : [];
        fullscreenBelow = manager ? manager.hasFullscreen(name) : false;
        activeStageExists = manager ? manager.hasActiveStage(name) : false;
        tilingTileVisible = manager ? manager.hasMultiwindowStage(name) : false;
        tilingLayouts = manager ? manager.listTilingLayouts() : [];
        tilingLayoutId = manager ? manager.activeTilingLayoutId(name) : "";
        tilingActive = manager ? manager.isStageTiled(name) : false;
        let active = null;
        for (const l of tilingLayouts) {
            if (l.id === tilingLayoutId) {
                active = l;
                break;
            }
        }
        activeTilingLayout = active || (tilingLayouts.length ? tilingLayouts[0] : null);
        syncModel();
        refreshCover();
        refreshSnap();
    }

    function refreshCover() {
        if (!output || !manager) {
            cover = 0;
            return;
        }
        // Only the visible tile column counts as the strip: the strip window
        // has transparent padding on each side, so tiled windows can use a
        // narrow gap right up to the visible strip edge.
        const colX = area.x + (stripOnRight ? area.width - stripWidth : 0);
        cover = manager.stripCover(String(output.name), colX + pad, colX + stripWidth - pad);
    }

    function refreshSnap() {
        if (!output || !manager) {
            snapPreview = null;
            return;
        }
        snapPreview = manager.tilingSnap(String(output.name));
    }

    onRevisionChanged: refresh()
    onGeomRevisionChanged: {
        refreshCover();
        refreshSnap();
    }
    onOutputChanged: refresh()
    onManagerChanged: refresh()
    onStripEnabledChanged: refresh()
    Component.onCompleted: refresh()

    // --- show / hide -------------------------------------------------------
    property bool peeking: false
    // 0 = slid out, 1 = fully in. Everything visual follows this.
    readonly property bool revealed: hasContent && !popupAbove
        && (!overlapped || peeking || dragging || tilingPanelOpen)
    property real reveal: revealed ? 1 : 0
    Behavior on reveal {
        // Fast when a popup/menu opens on top so it isn't drawn over for long.
        NumberAnimation { duration: strip.popupAbove ? 90 : strip.duration; easing.type: Easing.OutCubic }
    }

    onOverlappedChanged: if (!overlapped) peeking = false
    onPopupAboveChanged: {
        if (popupAbove) {
            peeking = false;
            closeTilingPanel();
        }
    }
    onHasContentChanged: {
        if (!hasContent) {
            endDrag(Qt.point(-1, -1));
            closeTilingPanel();
        }
    }
    onTilingTileVisibleChanged: {
        if (!tilingTileVisible)
            closeTilingPanel();
    }

    function setTilingHover(kind, hovered) {
        if (kind === "tile")
            tilingTileHovered = hovered;
        else
            tilingPanelHovered = hovered;
        if (tilingTileHovered || tilingPanelHovered) {
            tilingCloseTimer.stop();
            tilingPanelOpen = true;
        } else if (!renameDialog.visible) {
            tilingCloseTimer.restart();
        }
    }

    function closeTilingPanel() {
        tilingCloseTimer.stop();
        tilingPanelOpen = false;
        tilingTileHovered = false;
        tilingPanelHovered = false;
    }

    function openLayoutRename(id, name) {
        if (!tilingPanel)
            return;
        const px = strip.x + tilingPanel.x + 8;
        const py = Math.max(strip.y + 8,
            Math.min(strip.y + strip.height - renameDialog.height - 8,
                strip.y + tilingPanel.y + 48));
        renameDialog.openFor(id, name, px, py, tilingPanel.width - 16);
    }

    Timer {
        id: tilingCloseTimer
        interval: 220
        onTriggered: {
            if (!strip.tilingTileHovered && !strip.tilingPanelHovered && !renameDialog.visible)
                strip.tilingPanelOpen = false;
        }
    }

    Timer {
        id: unpeek
        interval: 350
        onTriggered: if (!hover.hovered && !strip.dragging) strip.peeking = false
    }

    title: StageCore.STRIP_TITLE
    color: "transparent"
    // No Qt.Tool: it contains the Qt.Popup bit, which makes KWin treat the
    // strip as a popup that grabs focus and is dismissed by the next click
    // elsewhere. BypassWindowManagerHint stops KWin from re-centering it.
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus | Qt.BypassWindowManagerHint
    readonly property bool wantedVisible: hasContent || reveal > 0.001
    visible: wantedVisible
    // If anything outside QML hides the window, Qt replaces our binding with a
    // plain false and the strip would never come back. Put the binding back.
    onVisibleChanged: {
        if (!visible && wantedVisible)
            Qt.callLater(() => {
                strip.visible = Qt.binding(() => strip.wantedVisible);
            });
    }

    x: area.x + (stripOnRight ? area.width - width : 0)
    y: area.y
    height: area.height
    width: (dragging || snapActive) ? area.width
        : tilingPanelOpen ? Math.min(area.width, stripWidth + panelGap + panelWidth)
        : (reveal > 0.001 || !overlapped ? stripWidth : handleWidth)
    onDraggingChanged: if (dragging) closeTilingPanel()

    // --- stage list, kept in a ListModel so the view can animate changes ----
    property var stageById: ({})
    ListModel { id: stageModel }

    function syncModel() {
        const map = {};
        const ids = [];
        for (const s of stages) {
            if (!s) continue;
            map[s.id] = s;
            ids.push(s.id);
        }
        stageById = map;
        // Remove stages that left the strip first (so indices below line up).
        for (let i = stageModel.count - 1; i >= 0; i--) {
            if (ids.indexOf(stageModel.get(i).sid) < 0)
                stageModel.remove(i);
        }
        // Then insert new ones and move existing ones into their new position.
        for (let i = 0; i < ids.length; i++) {
            let j = -1;
            for (let k = i; k < stageModel.count; k++) {
                if (stageModel.get(k).sid === ids[i]) {
                    j = k;
                    break;
                }
            }
            if (j < 0)
                stageModel.insert(i, { sid: ids[i] });
            else if (j !== i)
                stageModel.move(j, i, 1);
        }
    }

    // --- dragging a strip stage ---------------------------------------------
    property bool dragging: false
    property var dragStage: null
    // The specific window picked from an expanded grouped tile, or null to
    // drag the stage's front window.
    property var dragWindow: null
    property point dragPos: Qt.point(0, 0)

    // Whether a point (window coordinates) lies over the strip column.
    function inStripColumn(pos) {
        return stripOnRight
            ? pos.x >= area.width - stripWidth && pos.x <= area.width
            : pos.x >= 0 && pos.x <= stripWidth
    }

    readonly property bool dropActive: dragging && !inStripColumn(dragPos)

    // Index of the strip tile under a point, or -1.
    function stageIndexAt(pos) {
        if (!dragging)
            return -1;
        for (let i = 0; i < stageModel.count; i++) {
            const item = stageList.itemAtIndex(i);
            if (!item)
                continue;
            const local = rootItem.mapToItem(item, pos.x, pos.y);
            if (local.x >= 0 && local.x <= item.width && local.y >= 0 && local.y <= item.height)
                return i;
        }
        return -1;
    }

    readonly property int dragOverIndex: dragging ? stageIndexAt(dragPos) : -1
    // Stage id under the pointer when it is another tile (not the dragged one).
    readonly property int dropStageId: {
        if (!dragging || dragOverIndex < 0)
            return -1;
        const s = stages[dragOverIndex];
        if (!s || (dragStage && s.id === dragStage.id))
            return -1;
        return s.id;
    }
    // Over empty strip space while dragging a window out of a multi-window stack.
    readonly property bool dropSeparate: dragging && inStripColumn(dragPos)
        && dragOverIndex < 0 && dragStage && dragStage.windows
        && dragStage.windows.length > 1

    function beginDrag(stage, pos, win) {
        dragStage = stage;
        dragWindow = win || null;
        dragPos = pos;
        dragging = true;
    }

    function endDrag(pos) {
        const stage = dragStage;
        const win = dragWindow;
        const wasDragging = dragging;
        const overIndex = wasDragging ? stageIndexAt(pos) : -1;
        const targetStage = overIndex >= 0 ? stages[overIndex] : null;
        const onShownStage = wasDragging && !inStripColumn(pos);
        const onStrip = wasDragging && inStripColumn(pos);
        dragging = false;
        dragStage = null;
        dragWindow = null;
        if (!wasDragging || !stage || !manager)
            return;
        if (onShownStage) {
            // Add the selected window to the active stage.
            manager.mergeIntoActive(stage.id, win);
        } else if (targetStage && targetStage.id !== stage.id) {
            // Drop on another strip tile: group into that stage.
            manager.mergeIntoStage(stage.id, targetStage.id, win);
        } else if (overIndex < 0 && onStrip) {
            // Drop on empty strip space: separate the window into its own tile.
            manager.separateWindow(stage.id, win);
        }
        // Dropping on its own tile cancels.
    }

    Item {
        id: rootItem
        anchors.fill: parent

        // The strip window sits above the desktop even in its transparent
        // areas, so a click on the desktop visible behind the strip never
        // reaches KWin's desktop window. Forward it: stash the shown stage
        // (minimize/hide its windows) just like clicking the wallpaper does.
        MouseArea {
            id: desktopBackground
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: {
                if (strip.tilingPanelOpen) {
                    strip.closeTilingPanel();
                    return;
                }
                if (!strip.revealed || strip.dragging || strip.snapPreview !== null)
                    return;
                if (strip.manager && strip.output)
                    strip.manager.desktopClicked(String(strip.output.name));
            }
            onWheel: wheel => {
                const dy = wheel.pixelDelta.y !== 0
                    ? wheel.pixelDelta.y
                    : wheel.angleDelta.y / 2;
                if (strip.stageScrollable) {
                    strip.scrollStages(-dy);
                    wheel.accepted = true;
                }
            }
        }

        HoverHandler {
            id: hover
            onHoveredChanged: {
                if (hovered && strip.overlapped && !strip.popupAbove)
                    strip.peeking = true;
                else if (!hovered)
                    unpeek.restart();
            }
        }

        Item {
            id: content
            width: strip.stripWidth
            height: parent.height
            x: strip.stripOnRight
                ? (strip.width - strip.stripWidth) + (1 - strip.reveal) * (strip.stripWidth + 10)
                : -(1 - strip.reveal) * (strip.stripWidth + 10)
            opacity: strip.reveal

            // One wheel handler for the whole strip column, so scrolling works
            // wherever the pointer is (tiles, stacks, the layouts tile, or
            // empty strip space), not only while a grouped tile is fanned out.
            WheelHandler {
                id: stripWheel
                enabled: strip.stageScrollable && strip.revealed && !strip.dragging
                onWheel: wheel => {
                    const dy = wheel.pixelDelta.y !== 0
                        ? wheel.pixelDelta.y
                        : wheel.angleDelta.y / 2;
                    if (dy !== 0) {
                        strip.scrollStages(-dy);
                        wheel.accepted = true;
                    }
                }
            }

            TilingLayoutsTile {
                id: tilingTile
                visible: strip.tilingTileVisible
                x: strip.pad
                y: strip.listTop
                width: strip.tileWidth
                aspect: strip.aspect
                currentLayout: strip.activeTilingLayout
                panelOpen: strip.tilingPanelOpen
                tilingActive: strip.tilingActive
                tileRotation: strip.stripOnRight ? -strip.tileRotation : strip.tileRotation
                onHoverChanged: hovered => strip.setTilingHover("tile", hovered)
                onClicked: {
                    strip.tilingTileHovered = true;
                    tilingCloseTimer.stop();
                    strip.tilingPanelOpen = true;
                }
                onWheelScrolled: dy => strip.scrollStages(dy)
            }

            Item {
                id: stageViewport
                // Clip vertically for scrolling, but span the whole strip
                // width so hover scaling and the tile edge padding on the left
                // are never cut off.
                x: 0
                y: strip.listMetrics.listY
                width: strip.stripWidth
                height: strip.listMetrics.listHeight
                clip: true

                ListView {
                    id: stageList
                    x: strip.pad
                    y: 0
                    width: strip.tileWidth
                    height: parent.height
                    // Scrolling is driven by the wheel handlers above and on
                    // each tile. The ListView itself stays non-interactive so
                    // tile clicks and drags keep working.
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: strip.stageGap
                    model: stageModel
                    onContentHeightChanged: strip.clampStageScroll()
                    onHeightChanged: strip.clampStageScroll()

                    delegate: StageTile {
                        required property int sid
                        width: stageList.width
                        aspect: strip.aspect
                        current: strip.stageById[sid]
                        beingDragged: strip.dragging && strip.dragStage && strip.dragStage.id === sid
                        dragActive: strip.dragging
                        dropTarget: strip.dropStageId === sid
                        tileRotation: strip.stripOnRight ? -strip.tileRotation : strip.tileRotation
                        mirrorStack: strip.stripOnRight
                        tileShadow: strip.tileShadow
                        compactCountLabel: strip.compactCountLabel
                        onActivated: win => {
                            if (!strip.manager)
                                return;
                            // Picking a card in a split grouped tile focuses that
                            // window; a plain click shows the most recent window.
                            if (win)
                                strip.manager.switchToWindow(sid, win);
                            else
                                strip.manager.switchTo(sid);
                        }
                        onDragStarted: (pos, win) => strip.beginDrag(stage, pos, win)
                        onDragMoved: pos => strip.dragPos = pos
                        onDragFinished: pos => strip.endDrag(pos)
                        onWheelScrolled: dy => strip.scrollStages(dy)
                    }

                    // A stage you leave flies in from the screen; a stage you pick
                    // flies out toward it, roughly like macOS.
                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: strip.duration }
                            NumberAnimation { property: "scale"; from: 1.35; to: 1; duration: strip.duration + 60; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "x"; from: strip.stripWidth; to: 0; duration: strip.duration + 60; easing.type: Easing.OutCubic }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0; duration: strip.duration }
                            NumberAnimation { property: "scale"; to: 1.35; duration: strip.duration; easing.type: Easing.InCubic }
                            NumberAnimation { property: "x"; to: strip.stripWidth; duration: strip.duration; easing.type: Easing.InCubic }
                        }
                    }
                    displaced: Transition {
                        NumberAnimation { properties: "x,y"; duration: strip.duration; easing.type: Easing.OutCubic }
                        NumberAnimation { properties: "opacity,scale"; to: 1; duration: strip.duration }
                    }
                    move: Transition {
                        NumberAnimation { properties: "x,y"; duration: strip.duration; easing.type: Easing.OutCubic }
                    }
                }
            }

            // Slim indicator so a long, scrolled stage list is discoverable.
            Rectangle {
                id: stageScrollTrack
                visible: strip.stageScrollable
                x: strip.stripWidth - strip.pad + strip.scrollIndicatorGap
                y: stageViewport.y
                width: strip.scrollIndicatorWidth
                height: stageViewport.height
                radius: strip.scrollIndicatorWidth / 2
                color: Qt.rgba(1, 1, 1, 0.10)

                Rectangle {
                    width: parent.width
                    radius: parent.radius
                    height: Math.max(24, parent.height * Math.min(1,
                        stageViewport.height / Math.max(1, stageList.contentHeight)))
                    y: {
                        const range = Math.max(0, stageList.contentHeight - stageList.height);
                        const slack = parent.height - height;
                        return range > 0 ? slack * (stageList.contentY / range) : 0;
                    }
                    color: Qt.rgba(1, 1, 1, 0.45)
                }
            }

            // Hint when dropping on empty strip space would separate a window.
            Rectangle {
                visible: strip.dropSeparate
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: strip.pad
                width: sepLabel.implicitWidth + 20
                height: sepLabel.implicitHeight + 10
                radius: height / 2
                color: Qt.alpha(Kirigami.Theme.highlightColor, 0.9)
                z: 30

                Text {
                    id: sepLabel
                    anchors.centerIn: parent
                    text: "Release to separate"
                    color: Kirigami.Theme.highlightedTextColor
                    font.pixelSize: 11
                    font.bold: true
                }
            }
        }

        // Layout options for the Tiling layouts tile. It opens beside the strip
        // (never on top of it), extending the strip window to make room.
        TilingPanel {
            id: tilingPanel
            z: 36
            visible: strip.tilingPanelOpen && strip.reveal > 0.5
            enabled: visible
            x: strip.stripOnRight
                ? content.x - width - strip.panelGap
                : content.x + strip.stripWidth + strip.panelGap
            y: Math.max(8, Math.min(strip.height - height - 8, tilingTile.y))
            layouts: strip.tilingLayouts
            activeId: strip.tilingLayoutId
            tilingActive: strip.tilingActive
            onLayoutSelected: function (id) {
                if (!strip.manager || !strip.output)
                    return;
                strip.manager.selectTilingLayout(id, String(strip.output.name));
                strip.closeTilingPanel();
            }
            onUntileRequested: {
                if (strip.manager && strip.output)
                    strip.manager.untile(String(strip.output.name));
                strip.closeTilingPanel();
            }
            onSaveRequested: {
                if (strip.manager && strip.output)
                    strip.manager.saveCustomTilingLayout(String(strip.output.name));
            }
            onReorderRequested: function (from, to) {
                if (strip.manager)
                    strip.manager.reorderTilingLayout(from, to);
            }
            onRenameRequested: function (id, name) {
                strip.openLayoutRename(id, name);
            }
            onDeleteRequested: function (id) {
                if (strip.manager)
                    strip.manager.deleteTilingLayout(id);
            }
            onHoverChanged: hovered => strip.setTilingHover("panel", hovered)
        }

        // Highlight the grid cell a dragged window will snap into.
        Rectangle {
            visible: strip.snapPreview !== null
            x: strip.snapPreview ? strip.snapPreview.rect.x - strip.area.x : 0
            y: strip.snapPreview ? strip.snapPreview.rect.y - strip.area.y : 0
            width: strip.snapPreview ? strip.snapPreview.rect.width : 0
            height: strip.snapPreview ? strip.snapPreview.rect.height : 0
            radius: 10
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.20)
            border.width: 3
            border.color: Kirigami.Theme.highlightColor
            z: 35
        }

        // Drop target over the shown stage while a thumbnail is dragged.
        Rectangle {
            visible: strip.dragging
            x: strip.stripOnRight ? 24 : strip.stripWidth + 24
            y: 24
            width: Math.max(0, rootItem.width - strip.stripWidth - 48)
            height: Math.max(0, rootItem.height - 48)
            radius: 18
            color: Qt.alpha(Kirigami.Theme.highlightColor, strip.dropActive ? 0.22 : 0.08)
            border.width: 2
            border.color: Qt.alpha(Kirigami.Theme.highlightColor, strip.dropActive ? 0.9 : 0.35)
            Behavior on color { ColorAnimation { duration: 120 } }

            Text {
                anchors.centerIn: parent
                text: strip.dropActive ? "Release to add to this stage" : "Drag here to add to this stage"
                color: "white"
                style: Text.Outline
                styleColor: Qt.alpha("black", 0.5)
                font.pixelSize: 18
            }
        }

        // The thumbnail following the pointer. Created fresh for each drag so
        // the WindowThumbnail gets its client at construction time (assigning
        // it later does not produce a texture).
        Loader {
            id: ghost
            active: strip.dragging
            width: strip.tileWidth
            height: Math.round(width * strip.aspect)
            x: strip.dragPos.x - width / 2
            y: strip.dragPos.y - height / 2
            scale: strip.dropActive ? 1.25 : 1
            z: 40
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            sourceComponent: Item {
                readonly property var ghostClient: strip.dragWindow
                    ? strip.dragWindow
                    : (strip.dragStage && strip.dragStage.windows.length ? strip.dragStage.windows[0] : null)

                WindowThumbnail {
                    anchors.fill: parent
                    client: parent.ghostClient
                }
            }
        }
    }

    LayoutNameDialog {
        id: renameDialog
        onAccepted: function (id, name) {
            if (strip.manager)
                strip.manager.renameTilingLayout(id, name);
            strip.closeTilingPanel();
        }
        onCancelled: strip.closeTilingPanel()
    }
}
