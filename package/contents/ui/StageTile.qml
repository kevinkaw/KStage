// SPDX-License-Identifier: MIT
//
// One stage in the strip: live thumbnails, one app icon per window and a
// window-count badge. A stage holding several windows is drawn as a stack;
// hovering it splits the stack into one thumbnail per window (with titles) so
// a specific window can be picked. Click to switch to the stage (or the card
// under the pointer); drag and release over the shown stage to merge the two,
// onto another strip tile to group there, or onto empty strip space to
// separate the window (the strip window handles the actual drag, the tile only
// reports pointer positions).

import QtQuick
import QtQuick.Effects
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
    // Signed 3D Y-axis tilt in degrees: positive tilts the right side away
    // (left strip), negative tilts the left side away (right strip).
    property real tileRotation: 0
    // Mirror the collapsed stack so the cards fan toward the screen center
    // (false = left strip, true = right strip).
    property bool mirrorStack: false
    // Dark matte/shadow strength behind the tiles, 0 (none) to 100.
    property int tileShadow: 0
    // Window count badge: false = "3 windows", true = "3".
    property bool compactCountLabel: false
    // True while any tile in this strip is being dragged, so other tiles stay
    // collapsed (stable layout and drop-target hit testing).
    property bool dragActive: false
    // Highlighted while a dragged window would be grouped into this tile.
    property bool dropTarget: false

    signal activated(var win)
    signal dragStarted(point scenePos, var win)
    signal dragMoved(point scenePos)
    signal dragFinished(point scenePos)
    // Wheel over a tile scrolls the stage list (positive = toward the top).
    signal wheelScrolled(real contentDelta)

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
    readonly property bool expanded: hovering && grouped && !beingDragged && !dragActive
    onDragActiveChanged: if (dragActive && hovering) hovering = false

    // Apple-style rounded corners for the window thumbnails/cards.
    readonly property real cardRadius: 10

    // One icon per window in the stack, up to a sensible row width; the count
    // badge still shows the full total.
    readonly property int maxIcons: 5
    readonly property var iconWindows: winList.slice(0, maxIcons)
    readonly property int iconSize: grouped
        ? Kirigami.Units.iconSizes.small
        : Kirigami.Units.iconSizes.medium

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

        // Apple-style perspective tilt around the outer edge of the tile.
        transform: Rotation {
            origin.x: tile.tileRotation < 0 ? tile.width : 0
            origin.y: tile.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: tile.tileRotation
        }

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
                readonly property real winAspect: {
                    const g = card.modelData ? card.modelData.frameGeometry : null;
                    return g && g.height > 0 ? g.width / g.height : (tile.width / Math.max(1, tile.cardHeight));
                }
                // Collapsed stack order: back cards at the top-left, the front
                // card (index 0) at the bottom-right; the expanded fan keeps
                // that top-to-bottom order. `offset` is the diagonal step for
                // this card (larger for the front card).
                readonly property int stackCount: Math.min(tile.winCount, 3)
                readonly property real offset: (stackCount - 1 - index) * 6
                // Collapsed: at most three stacked cards. Expanded: every window.
                visible: tile.expanded || index < 3
                width: tile.width - (tile.expanded ? 0 : 12)
                height: tile.cardHeight
                x: tile.expanded ? 0 : (tile.mirrorStack ? 12 - offset : offset)
                y: tile.expanded
                    ? (tile.winCount - 1 - index) * tile.fanStride
                    : offset
                z: tile.expanded ? (card.active ? 2 : 1) : -index
                opacity: tile.expanded ? 1 : 1 - index * 0.2

                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160 } }

                // Optional dark matte/shadow behind the thumbnail. Default is
                // none (tileShadow == 0), leaving a clean, classy thumbnail.
                Rectangle {
                    visible: tile.tileShadow > 0
                    anchors.fill: parent
                    radius: tile.cardRadius
                    color: Qt.rgba(0, 0, 0, tile.tileShadow / 100)
                }

                // Thumbnail viewport, inset only when a shadow matte is on.
                // The window is cover-fitted (center-cropped) so windows of any
                // aspect ratio fill the card at one uniform size, then masked
                // with a rounded rectangle for macOS-style corners.
                Item {
                    id: thumbViewport
                    readonly property real inset: tile.tileShadow > 0 ? (tile.expanded ? 4 : 3) : 0
                    x: inset
                    y: inset
                    width: Math.max(1, card.width - 2 * inset)
                    height: Math.max(1, card.height - 2 * inset)
                    clip: true

                    Item {
                        id: thumbSource
                        anchors.fill: parent
                        clip: true
                        layer.enabled: true
                        visible: false

                        WindowThumbnail {
                            readonly property real viewAspect: thumbSource.width / Math.max(1, thumbSource.height)
                            readonly property bool wider: card.winAspect >= viewAspect
                            width: wider ? thumbSource.height * card.winAspect : thumbSource.width
                            height: wider ? thumbSource.height : thumbSource.width / Math.max(0.01, card.winAspect)
                            x: (thumbSource.width - width) / 2
                            y: (thumbSource.height - height) / 2
                            client: card.modelData
                        }
                    }

                    Rectangle {
                        id: thumbMask
                        anchors.fill: parent
                        radius: tile.cardRadius
                        color: "white"
                        layer.enabled: true
                        visible: false
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: thumbSource
                        maskEnabled: true
                        maskSource: thumbMask
                    }
                }

                // Selection / fan border drawn on top so it stays visible even
                // with no shadow matte around the thumbnail.
                Rectangle {
                    anchors.fill: parent
                    radius: tile.cardRadius
                    color: "transparent"
                    border.width: card.active ? 2 : (tile.expanded && tile.tileShadow > 0 ? 1 : 0)
                    border.color: card.active
                        ? Kirigami.Theme.highlightColor
                        : Qt.rgba(1, 1, 1, 0.18)
                    Behavior on border.color { ColorAnimation { duration: 100 } }
                    Behavior on border.width { NumberAnimation { duration: 100 } }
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
                        textFormat: Text.PlainText
                        color: "white"
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }

        // An icon for every opened window in the stack (not just the front
        // one), so a multi-app or multi-window group is readable at a glance.
        Row {
            id: appIcons
            visible: !tile.expanded && tile.winCount > 0
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: -4
            anchors.bottomMargin: -4
            spacing: 1
            z: 10

            Repeater {
                model: tile.iconWindows
                delegate: Kirigami.Icon {
                    required property var modelData
                    source: modelData ? modelData.icon : ""
                    width: tile.iconSize
                    height: width
                }
            }
        }

        // Highlight while a dragged window would be grouped into this tile.
        Rectangle {
            visible: tile.dropTarget
            anchors.fill: parent
            radius: tile.cardRadius + 2
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.18)
            border.width: 2
            border.color: Kirigami.Theme.highlightColor
            z: 20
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
                text: tile.stage
                    ? (tile.compactCountLabel ? String(tile.stage.count) : tile.stage.count + " windows")
                    : ""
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
        // Top slot holds the last window; the front window (index 0) is at the
        // bottom, matching the collapsed stack order.
        readonly property int hoveredIndex: {
            if (!tile.expanded || !containsMouse)
                return -1;
            const slot = Math.floor(mouseY / tile.fanStride);
            if (slot < 0 || slot >= tile.winCount)
                return -1;
            if ((mouseY - slot * tile.fanStride) > tile.cardHeight)
                return -1;
            return tile.winCount - 1 - slot;
        }

        onEntered: if (!tile.dragActive) tile.hovering = true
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
                // Capture which fanned-out card was under the pointer before
                // the tile collapses for the drag, so only that window moves.
                let win = null;
                if (tile.expanded) {
                    const slot = Math.floor(m.y / tile.fanStride);
                    if (slot >= 0 && slot < tile.winCount && (m.y - slot * tile.fanStride) <= tile.cardHeight)
                        win = tile.winList[tile.winCount - 1 - slot] || null;
                }
                tile.dragStarted(scene, win);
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
                const slot = Math.floor(m.y / tile.fanStride);
                const inCard = slot >= 0 && slot < tile.winCount && (m.y - slot * tile.fanStride) <= tile.cardHeight;
                const idx = tile.winCount - 1 - slot;
                if (inCard && tile.winList[idx])
                    tile.activated(tile.winList[idx]);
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
        onWheel: wheel => {
            const dy = wheel.pixelDelta.y !== 0
                ? wheel.pixelDelta.y
                : wheel.angleDelta.y / 2;
            tile.wheelScrolled(-dy);
            wheel.accepted = true;
        }
    }
}
