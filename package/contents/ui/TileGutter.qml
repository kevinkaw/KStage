// SPDX-License-Identifier: MIT
//
// Invisible drag handle placed over the empty gap between tiled windows.
// Dragging it adjusts the shared boundary and asks the manager to resize the
// neighbouring tiled windows so they keep fitting without overlaps.

import QtQuick
import QtQuick.Window as QW
import org.kde.kwin
import "../code/stagecore.mjs" as StageCore

QW.Window {
    id: gutter

    property var manager: null
    property var info: null
    property bool dragActive: false

    signal dragStarted()
    signal dragDelta(real delta)
    signal dragFinished()

    readonly property bool vertical: !!info && info.orientation === "vertical"
    readonly property rect gutterRect: info && info.rect ? info.rect : Qt.rect(0, 0, 1, 1)

    title: StageCore.GUTTER_TITLE
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus | Qt.BypassWindowManagerHint
    visible: !!info
    x: gutterRect.x
    y: gutterRect.y
    width: Math.max(1, gutterRect.width)
    height: Math.max(1, gutterRect.height)

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: gutter.vertical ? Qt.SplitHCursor : Qt.SplitVCursor

        property real startGlobal: 0

        function globalPos(mx, my) {
            return area.mapToItem(null, mx, my);
        }

        onPressed: mouse => {
            gutter.dragActive = true;
            const p = globalPos(mouse.x, mouse.y);
            startGlobal = gutter.vertical ? p.x : p.y;
            gutter.dragStarted();
        }
        onPositionChanged: mouse => {
            if (!gutter.dragActive)
                return;
            const p = globalPos(mouse.x, mouse.y);
            const cur = gutter.vertical ? p.x : p.y;
            gutter.dragDelta(cur - startGlobal);
        }
        onReleased: {
            if (!gutter.dragActive)
                return;
            gutter.dragActive = false;
            gutter.dragFinished();
        }
        onCanceled: {
            if (!gutter.dragActive)
                return;
            gutter.dragActive = false;
            gutter.dragFinished();
        }

        Rectangle {
            anchors.fill: parent
            radius: 3
            color: Qt.rgba(1, 1, 1, gutter.dragActive ? 0.22 : 0.10)
            visible: area.containsMouse || gutter.dragActive
        }
    }
}
