// SPDX-License-Identifier: MIT
//
// One stage in the strip: live thumbnails, the front window's app icon and a
// window-count badge. A stage holding several windows is drawn as a stack;
// hovering it splits the stack into one thumbnail per window (with titles) so
// a specific window can be picked. Click to switch to the stage (or the card
// under the pointer); drag and release over the shown stage to merge the two
// (the strip window handles the actual drag, the tile only reports pointer
// positions).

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

    signal activated(var win)
    signal dragStarted(point scenePos)
    signal dragMoved(point scenePos)
    signal dragFinished(point scenePos)

    onCurrentChanged: if (current) stage = current

    readonly property var winList: stage && stage.windows ? stage.windows : []
    readonly property int winCount: winList.length
    readonly property bool grouped: winCount > 1

    readonly property real cardHeight: Math.round(width * aspect)
    readonly property real fanGap: 8
    readonly property real fanStride: cardHeight + fanGap

    // Hovering a grouped tile fans it out into separate thumbnails; starting a
    // drag collapses it again so only the drag ghost moves.
    property bool hovering: false
    readonly property bool expanded: hovering && grouped && !beingDragged

    // Collapsed: one stack card plus room for the stack offsets. Expanded: one
    // full card per window, separated by fanGap.
    height: expanded
        ? Math.max(1, winCount) * cardHeight + Math.max(0, winCount - 1) * fanGap
        : cardHeight + 12
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Item {
        id: visual
        width: tile.width
        height: tile.height
        scale: pointer.containsMouse && !tile.beingDragged && !tile.expanded ? 1.06 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        Repeater {
            // windows[0] is the stage's most recent window.
            model: tile.winList
            delegate: Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool active: tile.expanded && pointer.hoveredIndex === index
                readonly property string title: {
                    const w = card.modelData;
                    return w ? String(w.captionNormal || w.caption || "") : "";
                }
                // Collapsed: at most three stacked cards. Expanded: every window.
                visible: tile.expanded || index < 3
                width: tile.width - (tile.expanded ? 0 : 12)
                height: tile.cardHeight
                x: tile.expanded ? 0 : index * 6
                y: tile.expanded ? index * tile.fanStride : index * 6
                z: tile.expanded ? (card.active ? 2 : 1) : -index
                opacity: tile.expanded ? 1 : 1 - index * 0.2

                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160 } }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: Qt.rgba(0, 0, 0, 0.45)
                    border.width: card.active ? 2 : (tile.expanded ? 1 : 0)
                    border.color: card.active
                        ? Kirigami.Theme.highlightColor
                        : Qt.rgba(1, 1, 1, 0.18)
                    Behavior on border.color { ColorAnimation { duration: 100 } }
                    Behavior on border.width { NumberAnimation { duration: 100 } }
                }

                WindowThumbnail {
                    anchors.fill: parent
                    anchors.margins: tile.expanded ? 4 : 3
                    client: card.modelData
                }

                // Expanded cards carry the window title so the windows of one
                // application can be told apart.
                Rectangle {
                    visible: tile.expanded
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 4
                    height: 22
                    radius: 6
                    color: Qt.rgba(0, 0, 0, 0.68)

                    Kirigami.Icon {
                        id: captionIcon
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14
                        height: 14
                        source: card.modelData ? card.modelData.icon : ""
                    }
                    Text {
                        anchors.left: captionIcon.right
                        anchors.leftMargin: 4
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.title
                        color: "white"
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }

        Kirigami.Icon {
            visible: !tile.expanded
            source: tile.winList.length ? tile.winList[0].icon : ""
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
            visible: tile.grouped && !tile.expanded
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

        // Which expanded card is under the pointer (-1 outside them / in a gap).
        readonly property int hoveredIndex: {
            if (!tile.expanded || !containsMouse)
                return -1;
            const i = Math.floor(mouseY / tile.fanStride);
            if (i < 0 || i >= tile.winCount)
                return -1;
            return (mouseY - i * tile.fanStride) <= tile.cardHeight ? i : -1;
        }

        onEntered: tile.hovering = true
        onExited: tile.hovering = false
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
                return;
            }
            if (tile.expanded) {
                const i = Math.floor(m.y / tile.fanStride);
                const inCard = i >= 0 && i < tile.winCount && (m.y - i * tile.fanStride) <= tile.cardHeight;
                if (inCard && tile.winList[i])
                    tile.activated(tile.winList[i]);
            } else {
                tile.activated(null);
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
