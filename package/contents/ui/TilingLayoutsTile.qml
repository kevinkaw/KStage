// SPDX-License-Identifier: MIT
//
// The fixed "Tiling layouts" tile at the top of the strip. It shows a small
// preview of the active grid. Hovering it opens the layout options panel beside
// the strip (the panel itself lives in Strip.qml / TilingPanel.qml).

import QtQuick
import org.kde.kirigami as Kirigami
import "../code/stagecore.mjs" as StageCore

Item {
    id: tile

    property var currentLayout: null
    property bool panelOpen: false
    property bool tilingActive: false
    property real aspect: 0.6
    property real tileRotation: 0
    property int tileShadow: 0

    signal hoverChanged(bool hovered)
    signal clicked()
    // Wheel over the tile scrolls the stage list below it.
    signal wheelScrolled(real contentDelta)

    readonly property real cardWidth: Math.max(1, width - 12)
    readonly property real cardHeight: Math.round(width * aspect)
    readonly property real cardRadius: 10
    readonly property var previewRects: StageCore.tilingLayoutPreviewRects(
        tile.currentLayout || { kind: "grid" })

    implicitHeight: cardHeight + 12
    height: implicitHeight

    Item {
        id: visual
        width: tile.width
        height: tile.height
        scale: pointer.containsMouse && !tile.panelOpen ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        transform: Rotation {
            origin.x: tile.tileRotation < 0 ? tile.width : 0
            origin.y: tile.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: tile.tileRotation
        }

        Rectangle {
            id: card
            width: tile.cardWidth
            height: tile.cardHeight
            radius: tile.cardRadius
            color: Qt.rgba(0.10, 0.11, 0.14, 0.92)
            border.width: tile.panelOpen || pointer.containsMouse || tile.tilingActive ? 2 : 1
            border.color: tile.panelOpen
                ? Kirigami.Theme.highlightColor
                : (tile.tilingActive ? Qt.alpha(Kirigami.Theme.highlightColor, 0.65)
                    : Qt.rgba(1, 1, 1, pointer.containsMouse ? 0.45 : 0.18))
        }

        // Small preview of the active layout's cells.
        Item {
            id: previewBox
            x: 10
            y: 9
            width: card.width - 20
            height: Math.max(1, card.height - 35)

            Repeater {
                model: tile.previewRects
                delegate: Rectangle {
                    required property var modelData
                    x: modelData.x * previewBox.width
                    y: modelData.y * previewBox.height
                    width: modelData.width * previewBox.width
                    height: modelData.height * previewBox.height
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.24)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.16)
                }
            }
        }

        // Title overlay, matching the window title strips on stage tiles.
        Rectangle {
            anchors.left: card.left
            anchors.right: card.right
            anchors.bottom: card.bottom
            anchors.margins: 4
            height: 22
            radius: 6
            color: Qt.rgba(0, 0, 0, 0.68)

            Text {
                anchors.centerIn: parent
                text: "Tiling layouts"
                color: "white"
                font.pixelSize: 10
                font.bold: true
                elide: Text.ElideRight
            }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onEntered: tile.hoverChanged(true)
        onExited: tile.hoverChanged(false)
        onClicked: tile.clicked()
        onWheel: wheel => {
            const dy = wheel.pixelDelta.y !== 0
                ? wheel.pixelDelta.y
                : wheel.angleDelta.y / 2;
            tile.wheelScrolled(-dy);
            wheel.accepted = true;
        }
    }
}
