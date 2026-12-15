import QtQuick
import Quickshell
import Quickshell.Widgets
import "../services" as Services
import "../widgets" as Widgets

// Overview content — hosted INSIDE the bar pill (mode "overview"), so
// SUPER+TAB morphs the pill itself into the filmstrip instead of
// mapping a separate window. Structure per workspace card:
//   header (number + current/count chip)
//   preview — the focused workspace shows its live monitor shot with
//     per-window tiles CROPPED from it at true geometry (the reference
//     quickshell-overview look); other workspaces draw the same tiles
//     schematically over a tonal plate. Drag a tile onto another card
//     to move its window there; middle-click closes it; click focuses.
//   window rows — icon + title + hover close, the readable targets
//
// Selection/keyboard state lives in Services.Overview (selWs/selWin);
// this file only draws and drives it. Arrow keys land here via the
// keyHandler below (the pill surface holds Exclusive keyboard focus
// while the mode is up — see Bar.qml's predicate).
Item {
    id: root

    readonly property int wsCount: Math.max(1, Services.Overview.workspaces.length)
    readonly property real cardW: Math.max(230,
        Math.min(330, (width - 32 - (wsCount - 1) * 16) / wsCount))

    // ---- keyboard: arrows drive the service selection, Enter jumps ----
    Item {
        id: keyHandler
        anchors.fill: parent
        focus: Services.Overview.open

        Keys.onEscapePressed: Services.Overview.close()
        Keys.onLeftPressed:   Services.Overview.navLeft()
        Keys.onRightPressed:  Services.Overview.navRight()
        Keys.onUpPressed:     Services.Overview.navUp()
        Keys.onDownPressed:   Services.Overview.navDown()
        Keys.onReturnPressed: Services.Overview.activateSelection()
    }

    Connections {
        target: Services.Overview
        function onOpenChanged() {
            if (Services.Overview.open) Qt.callLater(keyHandler.forceActiveFocus)
        }
        function onSelWsChanged() { flick.centerSel() }
    }
    onVisibleChanged: if (visible) Qt.callLater(keyHandler.forceActiveFocus)
    Component.onCompleted: if (visible) Qt.callLater(keyHandler.forceActiveFocus)

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: Math.max(width, filmRow.implicitWidth + 32)
        contentHeight: height

        Behavior on contentX {
            SpringAnimation {
                spring: Services.Motion.spatialSpring
                damping: Services.Motion.spatialDamping
            }
        }

        function centerSel() {
            const stride = root.cardW + 16
            const target = filmRow.x + Services.Overview.selWs * stride
                - (width - root.cardW) / 2
            contentX = Math.max(0, Math.min(target,
                Math.max(0, contentWidth - width)))
        }

        Row {
            id: filmRow
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(16, (flick.width - width) / 2)
            spacing: 16
            onWidthChanged: if (Services.Overview.open) Qt.callLater(flick.centerSel)

            Repeater {
                model: Services.Overview.workspaces

                delegate: Rectangle {
                    id: wsCard
                    required property var modelData
                    required property int index
                    readonly property int wsId: modelData.id
                    readonly property bool selected: index === Services.Overview.selWs
                    readonly property var wins: Services.Overview.windowsSorted(modelData)
                    readonly property bool hasShot: modelData.focused
                        && Services.Overview.shot !== ""
                        && modelData.monitor === Services.Overview.shotMonitor
                    readonly property real previewH:
                        (width - 32) * modelData.monitorH / Math.max(1, modelData.monitorW)

                    width: root.cardW
                    height: Math.min(flick.height - 16, 470)
                    radius: 28
                    color: Services.Colors.surfaceContainerHigh
                    border.width: selected ? 2 : 1
                    border.color: selected ? Services.Colors.accent
                        : Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.35)
                    opacity: Services.Overview.open ? 1 : 0

                    Behavior on border.color {
                        ColorAnimation {
                            duration: Services.Motion.effectsFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.standardCurve
                        }
                    }
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: Services.Motion.staggerDelay(index) }
                            NumberAnimation {
                                duration: Services.Motion.emphasizedEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.emphasizedDecelerate
                            }
                        }
                    }

                    // card-space click = switch workspace (rows/tiles on
                    // top consume their own clicks first)
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.Overview.switchWorkspace(modelData.id)
                    }

                    Column {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        // header: number/name + state chip
                        Item {
                            width: parent.width
                            height: 30

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                font.family: Services.Fonts.family
                                text: modelData.name
                                font.pixelSize: 20
                                font.bold: true
                                color: Services.Colors.text
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 24
                                radius: 12
                                width: chipT.implicitWidth + 18
                                color: modelData.focused ? Services.Colors.accent
                                                         : Services.Colors.surfaceContainerHighest

                                Text {
                                    id: chipT
                                    anchors.centerIn: parent
                                    font.family: Services.Fonts.family
                                    text: modelData.focused ? "current"
                                        : wins.length + (wins.length === 1 ? " window" : " windows")
                                    font.pixelSize: 11
                                    font.bold: modelData.focused
                                    color: modelData.focused
                                        ? Services.Colors.primaryText : Services.Colors.textMuted
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
                                          Services.Colors.outlineVariant.b, 0.35)
                        }

                        // ---------- preview plate ----------
                        Rectangle {
                            id: previewPlate
                            width: parent.width
                            height: wsCard.previewH
                            radius: 16
                            clip: true
                            color: Services.Colors.surfaceContainerHighest

                            // focused workspace: the real shot underneath
                            Image {
                                id: shotImg
                                anchors.fill: parent
                                visible: wsCard.hasShot
                                source: Services.Overview.shot !== ""
                                    ? "file://" + Services.Overview.shot + "?" + Services.Overview.shotSeq : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }

                            // empty-workspace glyph
                            Column {
                                anchors.centerIn: parent
                                spacing: 6
                                visible: wsCard.wins.length === 0

                                Widgets.MaterialIconSymbol {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    content: "desktop_windows"
                                    iconSize: 30
                                    customColor: Services.Colors.textMuted
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    font.family: Services.Fonts.family
                                    text: "Empty workspace"
                                    font.pixelSize: 11
                                    color: Services.Colors.textMuted
                                }
                            }

                            // window tiles at true geometry (scaled)
                            Repeater {
                                model: wsCard.wins

                                delegate: Rectangle {
                                    id: tile
                                    required property int index
                                    readonly property var win: wsCard.wins[index]
                                    readonly property real sc:
                                        (wsCard.hasShot && shotImg.implicitWidth > 0)
                                        ? shotImg.implicitWidth / wsCard.modelData.monitorW : 0

                                    x: Math.max(2, (win.x - wsCard.modelData.monitorX)
                                        * (previewPlate.width / wsCard.modelData.monitorW))
                                    y: Math.max(2, (win.y - wsCard.modelData.monitorY)
                                        * (previewPlate.height / wsCard.modelData.monitorH))
                                    width: Math.max(24, win.w
                                        * (previewPlate.width / wsCard.modelData.monitorW))
                                    height: Math.max(18, win.h
                                        * (previewPlate.height / wsCard.modelData.monitorH))
                                    radius: 6
                                    clip: true
                                    color: wsCard.hasShot ? "transparent"
                                        : Services.Colors.surfaceContainer
                                    border.width: 1
                                    border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                                          Services.Colors.outlineVariant.g,
                                                          Services.Colors.outlineVariant.b, 0.5)
                                    z: tileMa.dragging ? 10 : 1

                                    // live crop of this window from the shot:
                                    // the full shot offset inside the tile's
                                    // clip (Image.sourceRect is rejected by
                                    // this Qt build — offset is equivalent)
                                    Image {
                                        width: previewPlate.width
                                        height: previewPlate.height
                                        x: -tile.x
                                        y: -tile.y
                                        visible: tile.sc > 0
                                        source: Services.Overview.shot !== ""
                                            ? "file://" + Services.Overview.shot + "?" + Services.Overview.shotSeq : ""
                                        fillMode: Image.Stretch
                                        asynchronous: true
                                    }

                                    // label chip (schematic tiles + big crops)
                                    Row {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 4
                                        spacing: 4
                                        visible: tile.width >= 64

                                        IconImage {
                                            anchors.verticalCenter: parent.verticalCenter
                                            implicitSize: 12
                                            source: tile.win && tile.win.cls !== ""
                                                ? Quickshell.iconPath(String(tile.win.cls).toLowerCase(), true)
                                                : ""
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            font.family: Services.Fonts.family
                                            text: tile.win ? tile.win.title : ""
                                            font.pixelSize: 9
                                            color: Services.Colors.text
                                            elide: Text.ElideRight
                                            width: Math.min(implicitWidth, tile.width - 24)
                                            style: Text.Outline
                                            styleColor: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.65)
                                        }
                                    }

                                    // click = focus · middle-click = close ·
                                    // drag onto another card = move there
                                    MouseArea {
                                        id: tileMa
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        cursorShape: Qt.PointingHandCursor
                                        property bool dragging: false
                                        property real offX: 0
                                        property real offY: 0
                                        property real homeX: tile.x
                                        property real homeY: tile.y

                                        onPressed: (mouse) => {
                                            if (mouse.button === Qt.MiddleButton) {
                                                Services.Overview.closeWindow(tile.win.address)
                                                return
                                            }
                                            dragging = false
                                            offX = mouse.x
                                            offY = mouse.y
                                            homeX = tile.x
                                            homeY = tile.y
                                        }
                                        onPositionChanged: (mouse) => {
                                            if (!(mouse.buttons & Qt.LeftButton)) return
                                            if (!dragging
                                                && Math.abs(mouse.x - offX) + Math.abs(mouse.y - offY) > 10)
                                                dragging = true
                                            if (dragging) {
                                                tile.x = tile.homeX + (mouse.x - offX)
                                                tile.y = tile.homeY + (mouse.y - offY)
                                            }
                                        }
                                        onReleased: (mouse) => {
                                            if (!dragging) {
                                                Services.Overview.focusWindow(tile.win.address)
                                                return
                                            }
                                            dragging = false
                                            const g = tile.mapToGlobal(tile.width / 2, tile.height / 2)
                                            let target = null
                                            for (let i = 0; i < filmRow.children.length; i++) {
                                                const c = filmRow.children[i]
                                                if (c === wsCard) continue
                                                const p = c.mapFromGlobal(g.x, g.y)
                                                if (p.x >= 0 && p.x < c.width && p.y >= 0 && p.y < c.height) {
                                                    target = c
                                                    break
                                                }
                                            }
                                            tile.x = homeX
                                            tile.y = homeY
                                            if (target && target.wsId !== undefined)
                                                Services.Overview.moveWindowToWorkspace(
                                                    tile.win.address, target.wsId)
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- window rows ----------
                        Column {
                            width: parent.width
                            spacing: 4
                            visible: wsCard.wins.length > 0

                            Repeater {
                                model: Math.min(wsCard.wins.length, 6)

                                delegate: Rectangle {
                                    id: winRow
                                    required property int index
                                    readonly property var win: wsCard.wins[index]
                                    readonly property bool selected:
                                        wsCard.index === Services.Overview.selWs
                                        && index === Services.Overview.selWin

                                    width: parent.width
                                    height: 44
                                    radius: 22
                                    color: selected ? Services.Colors.accentSurface : "transparent"

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Services.Motion.effectsFast
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Services.Motion.standardCurve
                                        }
                                    }

                                    Row {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 10

                                        Item {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 24
                                            height: 24

                                            IconImage {
                                                id: winIcon
                                                anchors.centerIn: parent
                                                implicitSize: 22
                                                source: win && win.cls !== ""
                                                    ? Quickshell.iconPath(String(win.cls).toLowerCase(), true)
                                                    : ""
                                            }

                                            Widgets.MaterialIconSymbol {
                                                anchors.centerIn: parent
                                                visible: String(winIcon.source) === ""
                                                content: "window"
                                                iconSize: 20
                                                customColor: selected
                                                    ? Services.Colors.text : Services.Colors.textMuted
                                            }
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            font.family: Services.Fonts.family
                                            width: wsCard.width - 100
                                            elide: Text.ElideRight
                                            text: win ? win.title : ""
                                            font.pixelSize: 13
                                            font.bold: selected
                                            color: Services.Colors.text
                                        }
                                    }

                                    Rectangle {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 28
                                        height: 28
                                        radius: 14
                                        visible: rowMa.containsMouse
                                        color: closeMa.containsMouse
                                            ? Qt.rgba(Services.Colors.critical.r, Services.Colors.critical.g,
                                                      Services.Colors.critical.b, 0.25)
                                            : "transparent"

                                        Widgets.MaterialIconSymbol {
                                            anchors.centerIn: parent
                                            content: "close"
                                            iconSize: 15
                                            customColor: closeMa.containsMouse
                                                ? Services.Colors.critical : Services.Colors.textMuted
                                        }

                                        MouseArea {
                                            id: closeMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: Services.Overview.closeWindow(winRow.win.address)
                                        }
                                    }

                                    MouseArea {
                                        id: rowMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.Overview.focusWindow(winRow.win.address)
                                    }
                                }
                            }

                            Text {
                                visible: wsCard.wins.length > 6
                                font.family: Services.Fonts.family
                                text: "+" + (wsCard.wins.length - 6) + " more"
                                font.pixelSize: 11
                                color: Services.Colors.textMuted
                                leftPadding: 12
                            }
                        }
                    }
                }
            }
        }
    }
}
