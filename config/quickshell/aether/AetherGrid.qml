import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// The wallpaper grid shared by all three views: theme groups, the standalone
// local library, and wallhaven results. It reads Aether.viewModel and knows
// nothing about where the items came from — the only difference it draws is
// the `kind` field (a group card shows its wallpaper count, a wallpaper card
// shows which theme it already belongs to, if any).
//
// interactive stays on (it defaults to): that is what makes the mouse wheel
// scroll the grid, which the old carousel did not do at all.
Item {
    id: root

    property string emptyHint: "nothing here"
    property string loadingHint: "scanning ..."

    // Cards are sized by how wide ONE should be, not how many fit — the
    // old 236 px target packed six narrow cards into the grid, which read
    // as a contact sheet rather than as wallpaper. aether's own grid runs
    // four to five big ones across, and its S/M/L corner button picks
    // between three sizes.
    readonly property int targetW: {
        const lv = Services.Aether.gridSize
        return lv === 1 ? 210 : lv === 2 ? 360 : 560
    }
    readonly property int columns: Math.max(1, Math.floor(width / targetW))
    readonly property int cellW: Math.max(160, Math.floor(width / columns))
    // the cell is the wallpaper plus a footer strip under it — the strip
    // carries the resolution and the file size, exactly like aether's own
    // wallhaven grid.
    readonly property int cellH: Math.round(cellW * 0.60) + 30

    GridView {
        id: grid
        anchors.fill: parent
        clip: true
        model: Services.Aether.viewModel
        currentIndex: Services.Aether.currentIndex
        cellWidth: root.cellW
        cellHeight: root.cellH
        // Keys are handled one level up so the search box and the grid share
        // a single handler; letting GridView eat them would split the flow.
        keyNavigationEnabled: false
        boundsBehavior: Flickable.StopAtBounds

        // Any of these can cross the prefetch line: contentY while
        // scrolling, contentHeight when a page lands, atYEnd once layout
        // settles and the grid becomes scrollable at all.
        //
        // A contentHeight move while a restore is armed means the reset is
        // still moving: re-assert and push the settle window out. A
        // contentY move on its own is either that reset's clamp — which
        // the assertions above and below still catch — or the user
        // scrolling, which must not be fought.
        onContentYChanged: root.maybeLoadMore()
        onContentHeightChanged: {
            root.maybeLoadMore()
            if (root.pendingY >= 0) {
                root.heightDirty = true
                root.restoreNow()
                settleTimer.restart()
            }
        }
        onAtYEndChanged: root.maybeLoadMore()

        // No QtQuick.Controls in this config, so the scrollbar is drawn by
        // hand below rather than pulled in from a widget library.

        delegate: Item {
            id: cell
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight

            readonly property var it: Services.Aether.viewModel[cell.index] ?? null
            readonly property bool sel: cell.index === Services.Aether.currentIndex
            readonly property bool isGroup: it && it.kind === "group"

            // Selection halo, drawn in the 7px gutter the frame leaves
            // around the card so it reads as a ring around the whole cell
            // rather than as a tint on the wallpaper itself. The card's own
            // accent border alone was too easy to lose against a busy
            // image — you could not tell at a glance which one you were on.
            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 13
                color: "transparent"
                border.width: 2
                border.color: cell.sel ? Services.Colors.accent
                    : Qt.rgba(Services.Colors.low.r, Services.Colors.low.g,
                              Services.Colors.low.b, hover.hovered ? 0.45 : 0.2)
                Behavior on border.color { ColorAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
                // Drop shadow for selected state; subtle elevation on hover
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
            }

            // Keep the selected card in view when it moves off-screen (arrow
            // keys, filter re-sort, new search results landing).
            Connections {
                target: Services.Aether
                function onCurrentIndexChanged() {
                    if (cell.sel) grid.positionViewAtIndex(cell.index, GridView.Contain)
                }
            }

            Item {
                id: frame
                anchors.fill: parent
                anchors.margins: 7

                // The card's own click handler sits UNDER the card, so the
                // buttons inside the card (the hover action strip, "+ Extra",
                // the heart) get the click first and the card itself only
                // sees what they did not take.
                HoverHandler { id: hover }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    // Pressed state provides immediate feedback; release returns to
                    // normal. A click only ever SELECTS — including a click on the
                    // card that is already selected. Acting used to need a
                    // second click on the same card, which read as "one
                    // click applies it": a search pre-selects the first
                    // result, so clicking that one once already found it
                    // selected and immediately downloaded + applied it.
                    // Now only a double click (or Enter, or the footer's
                    // Create) downloads and applies.
                    onClicked: {
                        if (!cell.it) return
                        if (cell.isGroup) Services.Aether.openGroup(cell.it.theme)
                        else Services.Aether.select(cell.index)
                    }
                    onDoubleClicked: {
                        if (!cell.it || cell.isGroup) return
                        Services.Aether.activate()
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 16
                    // M3 tonal elevation: containerHigh at rest, stepping
                    // to containerHighest on hover; accent ring = selected
                    color: hover.hovered && !cell.sel
                        ? Services.Colors.surfaceContainerHighest
                        : Services.Colors.surfaceContainerHigh
                    border.width: cell.sel ? 2 : 1
                    border.color: cell.sel ? Services.Colors.accent
                        : Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, hover.hovered ? 0.55 : 0.35)
                    Behavior on border.color { ColorAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
                    clip: true

                    Image {
                        id: img
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: labelBar.top
                        source: cell.it ? Services.Aether.fileUrl(cell.it.preview) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        // Cap the decode: these are 4–6 K wallpapers, and only
                        // the size actually drawn should ever be in memory.
                        sourceSize.width: cell.sel ? 640 : 360
                    cache: true
                    }
                    // Subtle press feedback
                    Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }

                    // Position of this card in the loaded results. It used to
                    // sit top-right, but the heart lives there now (aether's
                    // own card carries the heart in the corner), so it
                    // moves to the bottom-left of the image, above the
                    // hover strip.
                    Rectangle {
                        visible: cell.sel
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        anchors.leftMargin: 6
                        height: selT.implicitHeight + 6
                        width: selT.implicitWidth + 12
                        radius: 5
                        // Pulsed background on selection
                        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, cell.sel ? 0.85 : 0.72)
                        border.width: 1
                        border.color: Services.Colors.accent
                        Behavior on color { ColorAnimation { duration: Services.Motion.effects; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
                        Text {
                            id: selT
                            anchors.centerIn: parent
                            text: (cell.index + 1) + " / " + Services.Aether.viewModel.length
                            color: Services.Colors.accent
                            font.family: Services.Fonts.family
                            font.pixelSize: 11
                            // Slight scale on selection. Scale has no
                            // easing property, so the easing lives on
                            // xScale/yScale instead.
                            transform: Scale {
                                xScale: cell.sel ? 1.05 : 1
                                yScale: cell.sel ? 1.05 : 1
                                Behavior on xScale {
                                    NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                                }
                                Behavior on yScale {
                                    NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                                }
                            }
                        }
                    }

                    // Count for a group. A wallpaper that already lives in a
                    // theme says so in its footer instead — the corner
                    // belongs to "+ Extra" now.
                    Rectangle {
                        visible: cell.isGroup
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        height: badgeT.implicitHeight + 8
                        width: badgeT.implicitWidth + 14
                        radius: 12
                        // Subtle pulse on group badges
                        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, cell.isGroup ? 0.62 : 0)
                        Behavior on color { ColorAnimation { duration: Services.Motion.effects; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
                        Text {
                            id: badgeT
                            anchors.centerIn: parent
                            text: cell.isGroup ? cell.it.sub : ""
                            color: Services.Colors.text
                            font.family: Services.Fonts.family
                            font.pixelSize: 11
                        }
                    }

                    // --- the hover action strip ------------------------------
                    // aether's own card: on hover it grows a row of
                    // actions over the bottom of the wallpaper — "Use" to
                    // turn it into a theme, then set-as-wallpaper, open in
                    // the editor and open externally.
                    Item {
                        id: hoverBar
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: labelBar.top
                        anchors.margins: 6
                        height: 38
                        visible: hover.hovered && cell.it && !cell.isGroup
                        opacity: hover.hovered && cell.it && !cell.isGroup ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.55)
                        }

                        Rectangle {
                            id: useBtn
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 4
                            anchors.leftMargin: 4
                            width: useT.implicitWidth + 22
                            height: 30
                            radius: 5
                            color: Services.Colors.accent
                            Text {
                                id: useT
                                anchors.centerIn: parent
                                text: "Use →"
                                color: Services.Colors.primaryText
                                font.family: Services.Fonts.family
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!cell.it) return
                                    Services.Aether.select(cell.index)
                                    Services.Aether.useSelected()
                                }
                            }
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Repeater {
                                model: [
                                    { glyph: "wallpaper", tip: "set as wallpaper" },
                                    { glyph: "edit", tip: "open in the editor" },
                                    { glyph: "open_in_new", tip: "open externally" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 30
                                    height: 30
                                    radius: 15
                                    color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.55)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.2)
                                    Widgets.MaterialIconSymbol {
                                        anchors.centerIn: parent
                                        content: modelData.glyph
                                        iconSize: 16
                                        customColor: "#e6e6e6"
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!cell.it) return
                                            Services.Aether.select(cell.index)
                                            if (modelData.tip === "set as wallpaper")
                                                Services.Aether.setWallpaper(cell.it)
                                            else if (modelData.tip === "open in the editor")
                                                Services.Aether.openEditor()
                                            else
                                                Services.Aether.openExternally(cell.it)
                                        }
                                    }
                                }
                            }

                            // --- delete this wallpaper --------------------
                            // Two-click arm: first click turns the button
                            // critical, second deletes the FILE (theme-
                            // manage.py guards the live wallpaper and a
                            // theme's last image). Group items and the
                            // standalone Local view only — never add-mode
                            // candidates or wallhaven remotes.
                            Rectangle {
                                visible: cell.it && !cell.isGroup
                                         && (cell.it.theme !== ""
                                             || Services.Aether.view === "local")
                                width: 30
                                height: 30
                                radius: 15
                                property bool armed: false
                                color: armed ? Services.Colors.critical
                                    : Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.55)
                                border.width: 1
                                border.color: armed ? Services.Colors.critical
                                    : Qt.rgba(1, 1, 1, 0.2)
                                scale: delMa.pressed ? 0.9 : 1

                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: "delete"
                                    iconSize: 16
                                    customColor: parent.armed ? "#ffffff" : "#e6e6e6"
                                }

                                Timer {
                                    id: delDisarm
                                    interval: 3500
                                    onTriggered: parent.armed = false
                                }

                                MouseArea {
                                    id: delMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!cell.it) return
                                        Services.Aether.select(cell.index)
                                        if (parent.armed) {
                                            parent.armed = false
                                            delDisarm.stop()
                                            Services.Aether.deleteWallpaper(cell.it)
                                        } else {
                                            parent.armed = true
                                            delDisarm.restart()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --- "+ Extra" ----------------------------------------
                    // the wallpaper joins a theme as an EXTRA background —
                    // it never changes a colour. It only makes sense against
                    // a theme: the one being added to, the one being
                    // browsed, or the one the card already lives in.
                    Rectangle {
                        visible: cell.it && !cell.isGroup
                                 && (Services.Aether.addTheme !== ""
                                     || Services.Aether.groupOpen
                                     || cell.it.sub !== "")
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        height: extraT.implicitHeight + 8
                        width: extraT.implicitWidth + 16
                        radius: 12
                        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.62)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.2)
                        Text {
                            id: extraT
                            anchors.centerIn: parent
                            text: "+ Extra"
                            color: Services.Colors.text
                            font.family: Services.Fonts.family
                            font.pixelSize: 11
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!cell.it) return
                                Services.Aether.select(cell.index)
                                Services.Aether.extraSelected()
                            }
                        }
                    }

                    // --- the heart ----------------------------------------
                    Rectangle {
                        visible: cell.it && !cell.isGroup
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 30
                        height: 30
                        radius: 15
                        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.55)
                        border.width: 1
                        border.color: Services.Aether.isFavorite(cell.it.path)
                            ? Services.Colors.accent
                            : Qt.rgba(1, 1, 1, 0.2)
                        scale: favMa.pressed ? 0.9 : 1

                        Behavior on scale {
                            SpringAnimation {
                                spring: Services.Motion.popSpring
                                damping: Services.Motion.popDamping
                            }
                        }
                        Behavior on border.color { ColorAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }
                        Widgets.MaterialIconSymbol {
                            anchors.centerIn: parent
                            content: Services.Aether.isFavorite(cell.it.path) ? "favorite" : "favorite_border"
                            fill: Services.Aether.isFavorite(cell.it.path) ? 1 : 0
                            customColor: Services.Aether.isFavorite(cell.it.path)
                                ? Services.Colors.accent : Services.Colors.text
                            iconSize: 17
                        }
                        MouseArea {
                            id: favMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!cell.it) return
                                Services.Aether.select(cell.index)
                                Services.Aether.toggleFavorite(cell.it.path)
                            }
                        }
                    }

                    // --- the footer ----------------------------------------
                    // "3840 × 2160" on the left, "1.7 MB" on the right —
                    // aether's own card footer.
                    Rectangle {
                        id: labelBar
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 26
                        radius: 8
                        // Elevated background on hover
                        color: Qt.rgba(
                            Services.Colors.surfaceAlt.r + (hover.hovered ? 3 : 0),
                            Services.Colors.surfaceAlt.g + (hover.hovered ? 3 : 0),
                            Services.Colors.surfaceAlt.b + (hover.hovered ? 3 : 0),
                            1
                        )
                        Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve } }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.left: parent.left
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width * 0.62
                            text: {
                                if (!cell.it) return ""
                                if (cell.isGroup) return cell.it.title
                                const res = cell.it.resolution || ""
                                if (res !== "") return res.replace("x", " × ")
                                return cell.it.title
                            }
                            color: Services.Colors.text
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.right: parent.right
                            anchors.rightMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                if (!cell.it || cell.isGroup) return ""
                                return Services.Aether.humanSize(cell.it.fileSize)
                            }
                            color: Services.Colors.textMuted
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }

    // ==================================================================
    // infinite scroll
    // ==================================================================
    // A page costs ~2 s end to end and almost all of it is network to
    // wallhaven.cc (aether itself burns ~0.15 s CPU), so waiting until the
    // viewport is literally at the tail — what this did before — leaves the
    // user parked on a static screen for two seconds. The next page is
    // therefore asked for while there is still about a screen of results
    // left to scroll through, and is usually landing by the time the bottom
    // is reached. The first page being too short to scroll still counts as
    // "at the end", so it keeps pulling until the grid fills.
    readonly property real prefetchScreens: 1.0

    // Cheap and safe to fire from every signal below: whMore() drops the
    // call while a fetch is in flight and stops at whLastPage, and each
    // page is taller than the margin, so this cannot run away and page
    // through the whole catalogue on its own.
    function maybeLoadMore() {
        if (Services.Aether.view !== "wallhaven") return
        const toEnd = grid.contentHeight - grid.contentY - grid.height
        if (toEnd <= grid.height * root.prefetchScreens) Services.Aether.whMore()
    }

    // ==================================================================
    // scroll preservation across rebuilds
    // ==================================================================
    // `viewModel` is a plain JS array, so assigning a new one is a model
    // RESET: every delegate is destroyed, contentHeight collapses, the
    // clamp drags contentY down to 0 — and the page that just landed then
    // appears under a viewport pinned at the top. That is the
    // "scrollbar jumps all the way back when new images load" bug.
    //
    // rebuildModel() brackets the assignment with two signals, so the
    // offset is snapshotted while the old delegates are still alive.
    // Only an append restores: a new search, an opened group or a view
    // switch should start at the top, which is why isAppend comes from
    // the service instead of being guessed from the item count.
    //
    // The restore is re-asserted from SEVERAL places on purpose. A reset
    // does not clamp contentY exactly once — it can zero it while the old
    // height is still being reported, then clamp again as the new height
    // arrives — and an early single write disarmed the guard, so the
    // later clamp won and the view landed on page 1 anyway (which is
    // exactly what was still being reported). Height changes extend the
    // settle window; when they stop, the user owns the scroll again.
    // There is deliberately no restore from onContentYChanged: that
    // would fight a genuine scroll.
    property real pendingY: -1        // offset to put back, -1 = disarmed
    property bool heightDirty: false  // contentHeight moved while armed

    function restoreNow() {
        if (root.pendingY < 0) return
        // collapse still in progress — the contentHeight handler retries
        if (grid.contentHeight <= 0) return
        const maxY = Math.max(0, grid.contentHeight - grid.height)
        const target = Math.min(root.pendingY, maxY)
        if (Math.abs(grid.contentY - target) > 1) grid.contentY = target
    }

    // Closes the window a beat after the last height change: until then
    // the reset may still be moving, afterwards the position is the
    // user's. A final assertion runs first, but only if heights actually
    // moved since we armed — that is the signature of a reset, whereas
    // quiet heights mean any offset difference is the user's own doing.
    Timer {
        id: settleTimer
        interval: 200
        onTriggered: {
            if (root.pendingY < 0) return
            if (root.heightDirty) root.restoreNow()
            root.pendingY = -1
            root.heightDirty = false
        }
    }

    Connections {
        target: Services.Aether

        // A page request just settled: re-run the prefetch check. This is
        // what the old blind whMorePending replay did, except now the
        // margin is re-applied instead of fetching unconditionally.
        function onWhMoreSettled() { root.maybeLoadMore() }

        // Fires BEFORE viewModel is reassigned, so contentY is still the
        // real, unclamped offset here.
        function onAboutToRebuild(isAppend) {
            root.pendingY = isAppend && grid.contentY > 0 ? grid.contentY : -1
            root.heightDirty = false
        }
        function onRebuildSettled() {
            if (root.pendingY < 0) return
            root.restoreNow()
            Qt.callLater(root.restoreNow)   // second pass if layout was still pending
            settleTimer.restart()
        }
    }

    // Empty / loading states — "no items" must always say WHY. Sibling of the
    // GridView: a child of a Flickable scrolls with the content, which would
    // send the hint off-screen on an empty grid.
    Column {
        anchors.centerIn: grid
        spacing: 8
        visible: Services.Aether.viewModel.length === 0
        Widgets.LoadingIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !Services.Aether.listLoaded
            running: !Services.Aether.listLoaded
            size: 34
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: !Services.Aether.listLoaded ? root.loadingHint : root.emptyHint
            color: Services.Colors.textMuted
            font.family: Services.Fonts.family
            font.pixelSize: 14
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: Services.Aether.listError !== ""
            text: Services.Aether.listError
            color: Services.Colors.critical
            font.family: Services.Fonts.family
            font.pixelSize: 12
        }
    }

    // Page-in-flight pill: a fetch is ~2 s of network and the footer's
    // "searching wallhaven ..." is easy to miss once the eye is down in
    // the grid. Anchored to the grid rather than the content, so it stays
    // put while the tail lands underneath it. Hidden while the grid is
    // empty — the centred hint above already says why in that case.
    Rectangle {
        readonly property bool isAppend: Services.Aether.whAppending
        visible: Services.Aether.view === "wallhaven"
              && Services.Aether.whSearching
              && Services.Aether.viewModel.length > 0
        anchors.horizontalCenter: grid.horizontalCenter
        anchors.bottom: grid.bottom
        anchors.bottomMargin: 12
        height: pillT.implicitHeight + 10
        width: pillT.implicitWidth + 20
        radius: 7
        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.62)
        border.width: 1
        border.color: Qt.rgba(Services.Colors.low.r, Services.Colors.low.g,
                              Services.Colors.low.b, 0.55)
        Text {
            id: pillT
            anchors.centerIn: parent
            text: parent.isAppend
                ? "loading page " + (Services.Aether.whPage + 1) + " ..."
                : "searching wallhaven ..."
            color: Services.Colors.text
            font.family: Services.Fonts.family
            font.pixelSize: 11
        }
    }

    // Hand-rolled scrollbar (this config uses no QtQuick.Controls).
    Rectangle {
        visible: grid.contentHeight > grid.height + 4
        anchors.right: grid.right
        width: 5
        height: Math.max(30, grid.height * grid.height / grid.contentHeight)
        radius: 3
        color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                       Services.Colors.text.b, 0.22)
        // grid fills this item, so root coordinates == grid coordinates.
        y: grid.height > 0
           ? (grid.height - height) * Math.max(0, Math.min(1, grid.contentY
               / Math.max(1, grid.contentHeight - grid.height)))
           : 0
    }
}

