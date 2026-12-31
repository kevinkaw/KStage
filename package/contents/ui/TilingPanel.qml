// SPDX-License-Identifier: MIT
//
// Hover panel opened from the "Tiling layouts" strip tile. It lists the tiling
// presets (and custom saved grids), lets one be picked, offers Untile and Save
// current layout, lets custom layouts be renamed/deleted, and lets the options
// be reordered by dragging a row.

import QtQuick
import org.kde.kirigami as Kirigami
import "../code/stagecore.mjs" as StageCore

Rectangle {
    id: panel

    property var layouts: []
    property string activeId: ""
    property bool tilingActive: false
    property int dragFrom: -1
    property int dragTo: -1

    signal layoutSelected(string id)
    signal untileRequested()
    signal saveRequested()
    signal reorderRequested(int from, int to)
    signal renameRequested(string id, string name)
    signal deleteRequested(string id)
    signal hoverChanged(bool hovered)

    readonly property int pad: 12
    readonly property int rowHeight: 56
    readonly property int rowGap: 8
    readonly property int rowStride: rowHeight + rowGap
    readonly property int buttonHeight: 40

    width: 260
    height: content.implicitHeight + 2 * pad
    radius: 14
    color: Qt.rgba(0.08, 0.09, 0.12, 0.97)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.16)

    HoverHandler {
        id: panelHover
        onHoveredChanged: panel.hoverChanged(hovered)
    }

    // Swallow clicks on the panel background so they do not reach the desktop.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
    }

    Column {
        id: content
        x: panel.pad
        y: panel.pad
        width: panel.width - 2 * panel.pad
        spacing: panel.rowGap

        Text {
            text: "Tiling layouts"
            color: "white"
            font.pixelSize: 12
            font.bold: true
            leftPadding: 2
        }

        Repeater {
            model: panel.layouts
            delegate: Item {
                id: rowItem
                required property var modelData
                required property int index
                readonly property bool active: panel.tilingActive && modelData.id === panel.activeId
                readonly property bool custom: modelData.kind === "custom"
                readonly property var previewRects: StageCore.tilingLayoutPreviewRects(modelData)

                width: content.width
                height: panel.rowHeight
                z: dragArea.dragging ? 50 : 0

                Rectangle {
                    id: card
                    x: 0
                    y: dragArea.dragging ? dragArea.dragDy : 0
                    width: parent.width
                    height: parent.height
                    radius: 10
                    color: rowItem.active
                        ? Qt.alpha(Kirigami.Theme.highlightColor, 0.24)
                        : (dragArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06))
                    border.width: rowItem.active || (panel.dragFrom >= 0 && panel.dragTo === rowItem.index) ? 2 : 1
                    border.color: rowItem.active
                        ? Kirigami.Theme.highlightColor
                        : (panel.dragFrom >= 0 && panel.dragTo === rowItem.index
                            ? Kirigami.Theme.highlightColor
                            : Qt.rgba(1, 1, 1, 0.12))
                    opacity: dragArea.dragging ? 0.88 : 1
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Item {
                        id: previewBox
                        x: 8
                        y: (parent.height - height) / 2
                        width: 44
                        height: 28

                        Repeater {
                            model: rowItem.previewRects
                            delegate: Rectangle {
                                required property var modelData
                                x: modelData.x * previewBox.width
                                y: modelData.y * previewBox.height
                                width: modelData.width * previewBox.width
                                height: modelData.height * previewBox.height
                                radius: 2
                                color: Qt.rgba(1, 1, 1, 0.32)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.16)
                            }
                        }
                    }

                    Text {
                        anchors.left: previewBox.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: rowItem.custom ? 70 : 28
                        anchors.verticalCenter: parent.verticalCenter
                        text: rowItem.modelData.name
                        textFormat: Text.PlainText
                        color: "white"
                        font.pixelSize: 12
                        font.bold: rowItem.active
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Text {
                        id: dragHandle
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: "≡"
                        color: Qt.rgba(1, 1, 1, 0.32)
                        font.pixelSize: 15
                    }
                }

                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                    property real pressY: 0
                    property real dragDy: 0
                    property bool dragging: false

                    onPressed: function (m) {
                        pressY = m.y;
                        dragDy = 0;
                        dragging = false;
                    }
                    onPositionChanged: function (m) {
                        if (!pressed)
                            return;
                        const dy = m.y - pressY;
                        if (!dragging && Math.abs(dy) > 8) {
                            dragging = true;
                            panel.dragFrom = rowItem.index;
                            panel.dragTo = rowItem.index;
                        }
                        if (dragging) {
                            dragDy = dy;
                            const count = panel.layouts.length;
                            const target = Math.max(0, Math.min(count - 1,
                                rowItem.index + Math.round(dy / panel.rowStride)));
                            panel.dragTo = target;
                        }
                    }
                    onReleased: {
                        if (dragging) {
                            const from = rowItem.index;
                            const to = panel.dragTo;
                            dragging = false;
                            dragDy = 0;
                            panel.dragFrom = -1;
                            panel.dragTo = -1;
                            if (to >= 0 && to !== from)
                                panel.reorderRequested(from, to);
                        } else {
                            panel.layoutSelected(rowItem.modelData.id);
                        }
                    }
                    onCanceled: {
                        dragging = false;
                        dragDy = 0;
                        panel.dragFrom = -1;
                        panel.dragTo = -1;
                    }
                }

                // Rename / delete controls for saved custom layouts. They sit
                // above the row MouseArea so clicking them does not select or
                // start dragging the row.
                Row {
                    visible: rowItem.custom && !dragArea.dragging
                    anchors.right: parent.right
                    anchors.rightMargin: 22
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    z: 5

                    Item {
                        width: 22
                        height: 26

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: 6
                            color: renameArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "✎"
                                color: Qt.rgba(1, 1, 1, 0.72)
                                font.pixelSize: 12
                            }
                        }

                        MouseArea {
                            id: renameArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.renameRequested(rowItem.modelData.id, rowItem.modelData.name)
                        }
                    }

                    Item {
                        width: 22
                        height: 26

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: 6
                            color: deleteArea.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.22) : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: Qt.rgba(1, 1, 1, 0.62)
                                font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: deleteArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.deleteRequested(rowItem.modelData.id)
                        }
                    }
                }
            }
        }

        // Untile returns to Cascade. Slightly separated from the grid options.
        Item {
            width: content.width
            height: panel.buttonHeight + 2

            Rectangle {
                x: 0
                y: 6
                width: parent.width
                height: panel.buttonHeight - 4
                radius: 9
                color: untileArea.containsMouse
                    ? Qt.rgba(1, 1, 1, 0.14)
                    : Qt.rgba(1, 1, 1, 0.05)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Text {
                    anchors.centerIn: parent
                    text: "Untile (revert to cascade)"
                    color: Qt.rgba(1, 1, 1, 0.86)
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: untileArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.untileRequested()
            }
        }

        Item {
            width: content.width
            height: panel.buttonHeight

            Rectangle {
                anchors.fill: parent
                radius: 9
                color: saveArea.containsMouse
                    ? Qt.rgba(1, 1, 1, 0.14)
                    : Qt.rgba(1, 1, 1, 0.05)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Text {
                    anchors.centerIn: parent
                    text: "Save current layout"
                    color: Qt.rgba(1, 1, 1, 0.86)
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: saveArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.saveRequested()
            }
        }
    }
}
