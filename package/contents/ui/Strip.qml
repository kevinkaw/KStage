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

    readonly property int pad: 14
    readonly property int handleWidth: 2
    readonly property int duration: 260

    // A fullscreen window on the shown stage hides the strip just like a window
    // covering its column: it slides out to the 2px handle and peeks back on
    // hover, so stages stay reachable.
    readonly property bool overlapped: cover !== 0 || fullscreenBelow
    readonly property bool popupAbove: cover === 2
    readonly property bool hasContent: stripEnabled && stages.length > 0
    readonly property real tileWidth: stripWidth - 2 * pad
    // Height of a collapsed tile (keep in sync with StageTile).
    readonly property real collapsedTileHeight: Math.round(tileWidth * aspect) + 12
    // Vertical position of the list computed from the collapsed tiles only,
    // so expanding a grouped tile on hover does not move it out from under the
    // pointer (tiles below it slide down instead).
    readonly property real listTop: {
        if (!stages.length) return pad;
        const h = stages.length * collapsedTileHeight + (stages.length - 1) * pad;
        return Math.max(pad, Math.round((height - h) / 2));
    }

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
        syncModel();
        refreshCover();
    }

    function refreshCover() {
        if (!output || !manager) {
            cover = 0;
            return;
        }
        const x0 = area.x + (stripOnRight ? area.width - stripWidth : 0);
        cover = manager.stripCover(String(output.name), x0, x0 + stripWidth);
    }

    onRevisionChanged: refresh()
    onGeomRevisionChanged: refreshCover()
    onOutputChanged: refresh()
    onManagerChanged: refresh()
    onStripEnabledChanged: refresh()
    Component.onCompleted: refresh()

    // --- show / hide -------------------------------------------------------
    property bool peeking: false
    // 0 = slid out, 1 = fully in. Everything visual follows this.
    readonly property bool revealed: hasContent && !popupAbove && (!overlapped || peeking || dragging)
    property real reveal: revealed ? 1 : 0
    Behavior on reveal {
        // Fast when a popup/menu opens on top so it isn't drawn over for long.
        NumberAnimation { duration: strip.popupAbove ? 90 : strip.duration; easing.type: Easing.OutCubic }
    }

    onOverlappedChanged: if (!overlapped) peeking = false
    onPopupAboveChanged: if (popupAbove) peeking = false
    onHasContentChanged: if (!hasContent) endDrag(Qt.point(-1, -1))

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
    width: dragging ? area.width : (reveal > 0.001 || !overlapped ? stripWidth : handleWidth)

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

            ListView {
                id: stageList
                x: strip.pad
                y: strip.listTop
                width: strip.tileWidth
                height: Math.max(0, parent.height - strip.pad - y)
                interactive: false
                spacing: strip.pad
                model: stageModel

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
}
