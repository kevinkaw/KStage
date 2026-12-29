// SPDX-License-Identifier: MIT
//
// One stage in the strip: up to three stacked live thumbnails, the front
// window's app icon and a window-count badge. Click to switch to the stage;
// drag and release over the shown stage to merge the two (the strip window
// handles the actual drag, the tile only reports pointer positions).

import QtQuick
import org.kde.kwin
import org.kde.kirigami as Kirigami

Item {
    id: tile

    // Latest view data for this stage, or undefined once it left the strip.
    property var current
    // What we draw. Keeps the last known stage so the tile is still visible
    // while its remove transition plays.
    property var stage
    property real aspect: 0.6
    property bool beingDragged: false

    signal activated
    signal dragStarted(point scenePos)
    signal dragMoved(point scenePos)
    signal dragFinished(point scenePos)

    onCurrentChanged: if (current) stage = current

    height: Math.round(width * aspect) + 12
    opacity: beingDragged ? 0.3 : 1
    Behavior on opacity { NumberAnimation { duration: 150 } }

    Item {
        id: visual
        width: tile.width
        height: tile.height
        scale: pointer.containsMouse && !tile.beingDragged ? 1.06 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        // A dark card behind everything, visible around the stack edges.
        Rectangle {
            x: 6
            y: 6
            width: visual.width - 12
            height: visual.height - 12
            radius: 8
            color: Qt.rgba(0, 0, 0, 0.4)
        }

        Repeater {
            // windows[0] is the stage's most recent window and is drawn on top.
            model: tile.stage ? tile.stage.windows : []
            delegate: WindowThumbnail {
                required property var modelData
                required property int index
                client: modelData
                z: -index
                x: index * 6
                y: index * 6
                width: visual.width - 12
                height: visual.height - 12
                opacity: 1 - index * 0.2
            }
        }

        Kirigami.Icon {
            source: tile.stage && tile.stage.windows.length ? tile.stage.windows[0].icon : ""
            width: Kirigami.Units.iconSizes.medium
            height: width
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: -4
            anchors.bottomMargin: -4
            z: 10
        }

        // Window-count badge: says how many windows this stage holds when it
        // holds more than one (the stacked cards behind the front thumbnail).
        Rectangle {
            visible: tile.stage && tile.stage.count > 1
            z: 10
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Math.max(height, countLabel.implicitWidth + 10)
            height: countLabel.implicitHeight + 4
            radius: height / 2
            color: Kirigami.Theme.highlightColor

            Text {
                id: countLabel
                anchors.centerIn: parent
                text: tile.stage ? tile.stage.count + " windows" : ""
                color: Kirigami.Theme.highlightedTextColor
                font.pixelSize: 10
                font.bold: true
            }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        preventStealing: true

        readonly property real threshold: 8
        property point pressPos
        property bool dragging: false

        onPressed: m => {
            pressPos = Qt.point(m.x, m.y);
            dragging = false;
        }
        onPositionChanged: m => {
            if (!pressed)
                return;
            const scene = tile.mapToItem(null, m.x, m.y);
            if (!dragging && Math.hypot(m.x - pressPos.x, m.y - pressPos.y) > threshold) {
                dragging = true;
                tile.dragStarted(scene);
            }
            if (dragging)
                tile.dragMoved(scene);
        }
        onReleased: m => {
            if (dragging) {
                dragging = false;
                tile.dragFinished(tile.mapToItem(null, m.x, m.y));
            } else {
                tile.activated();
            }
        }
        onCanceled: {
            if (dragging) {
                dragging = false;
                tile.dragFinished(Qt.point(-1, -1));
            }
        }
    }
}
