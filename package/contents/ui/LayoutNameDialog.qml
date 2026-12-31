// SPDX-License-Identifier: MIT
//
// Small focusable window for renaming a saved custom tiling layout. The strip
// itself uses WindowDoesNotAcceptFocus so it never steals keyboard focus from
// applications; this dialog is opened only for a rename and closes right away.

import QtQuick
import QtQuick.Window as QW
import org.kde.kirigami as Kirigami
import "../code/stagecore.mjs" as StageCore

QW.Window {
    id: dialog

    property string layoutId: ""

    signal accepted(string id, string name)
    signal cancelled()

    // Same title as the strip so the manager ignores this window as its own.
    // Qt.Popup is required for a KWin internal window to receive keyboard
    // events: KWin forwards keys to internal popup windows so the TextInput
    // can actually be typed into.
    title: StageCore.STRIP_TITLE
    color: "transparent"
    flags: Qt.Popup | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.BypassWindowManagerHint
    visible: false
    width: 260
    height: 104

    function openFor(id, name, px, py, w) {
        layoutId = id;
        x = Math.round(px);
        y = Math.round(py);
        width = Math.max(220, Math.round(w));
        input.text = name;
        visible = true;
        raise();
        requestActivate();
        Qt.callLater(() => {
            input.forceActiveFocus();
            input.selectAll();
        });
    }

    function commit() {
        if (!visible)
            return;
        const name = input.text.trim();
        if (!name)
            return;
        const id = layoutId;
        visible = false;
        accepted(id, name);
    }

    function cancel() {
        if (!visible)
            return;
        visible = false;
        cancelled();
    }

    onActiveChanged: {
        if (active && visible) {
            input.forceActiveFocus();
            input.selectAll();
        }
    }
    onClosing: function (close) {
        close.accepted = false;
        dialog.cancel();
    }

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: Qt.rgba(0.08, 0.09, 0.12, 0.98)
        border.width: 1
        border.color: Kirigami.Theme.highlightColor

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: 11
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }

        Text {
            x: 14
            y: 12
            text: "Rename layout"
            color: "white"
            font.pixelSize: 12
            font.bold: true
        }

        Rectangle {
            id: inputBg
            x: 12
            y: 34
            width: parent.width - 24
            height: 30
            radius: 7
            color: Qt.rgba(1, 1, 1, 0.08)
            border.width: 1
            border.color: input.activeFocus ? Kirigami.Theme.highlightColor : Qt.rgba(1, 1, 1, 0.18)

            TextInput {
                id: input
                anchors.fill: parent
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                verticalAlignment: TextInput.AlignVCenter
                color: "white"
                font.pixelSize: 12
                selectionColor: Kirigami.Theme.highlightColor
                selectedTextColor: "white"
                clip: true
                maximumLength: 40
                onAccepted: dialog.commit()
                Keys.onEscapePressed: dialog.cancel()
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            spacing: 6

            Rectangle {
                width: 58
                height: 24
                radius: 7
                color: cancelArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Text {
                    anchors.centerIn: parent
                    text: "Cancel"
                    color: Qt.rgba(1, 1, 1, 0.82)
                    font.pixelSize: 11
                }

                MouseArea {
                    id: cancelArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.cancel()
                }
            }

            Rectangle {
                width: 58
                height: 24
                radius: 7
                color: saveArea.containsMouse
                    ? Qt.alpha(Kirigami.Theme.highlightColor, 0.85)
                    : Qt.alpha(Kirigami.Theme.highlightColor, 0.6)

                Text {
                    anchors.centerIn: parent
                    text: "Save"
                    color: Kirigami.Theme.highlightedTextColor
                    font.pixelSize: 11
                    font.bold: true
                }

                MouseArea {
                    id: saveArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.commit()
                }
            }
        }
    }
}
