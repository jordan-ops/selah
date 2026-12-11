import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// Clock card — M3 Expressive, ONE view at a time (620x520 pill mode):
//   · Calendar (home): big clock/date header, full-width month grid —
//     future days are live (hover ring, task dots); clicking one flips
//     to that day's tasks. Weather + pomodoro sit below as tonal cards.
//   · Tasks: back button + the selected day's list (the clicked future
//     date, or today via the header Tasks chip / `clockcard tasks` IPC).
//     Undated legacy tasks live in the today bucket.
// Views crossfade+slide on a shared axis (Motion emphasized pair).
// Root stays transparent so the pill's panel layer does the frosting
// exactly like every sibling card.
Rectangle {
    id: root
    width: 620
    height: 520
    radius: 20  // Nebula port
    color: "transparent"

    // Refreshes once a minute so "today" stays correct across midnight.
    property var now: new Date()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.now = new Date() }

    readonly property int todayDate: now.getDate()
    readonly property int todayMonth: now.getMonth()
    readonly property int todayYear: now.getFullYear()

    // ——————— view state ———————
    property string view: "cal"               // "cal" | "tasks"
    property string selectedKey: todayKey     // "YYYY-MM-DD" of the tasks view

    function pad2(n) { return (n < 10 ? "0" : "") + n }
    function keyOf(d) {
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
    }
    readonly property string todayKey: keyOf(now)
    readonly property date selectedDate: {
        const p = selectedKey.split("-")
        return p.length === 3 ? new Date(+p[0], +p[1] - 1, +p[2]) : now
    }
    readonly property string selectedLabel:
        selectedDate.toLocaleDateString(Qt.locale(), "dddd, MMMM d")

    // tasks belonging to a day bucket: exact due match, plus legacy
    // undated tasks in today's bucket
    function tasksFor(key) {
        return Services.Tasks.items.filter(t =>
            (t.due || "") === key || (!t.due && key === root.todayKey))
    }
    readonly property var dayTasks: tasksFor(selectedKey)
    readonly property int dayDone: dayTasks.filter(t => t.done).length
    readonly property int todayOpen: tasksFor(todayKey).filter(t => !t.done).length

    function openTasksKey(key) {
        selectedKey = key
        view = "tasks"
        focusTimer.restart()
    }
    function goBack() { view = "cal" }

    // delayed focus: the view is still sliding in when this fires, and
    // a hidden item can't take focus (the CC password-field lesson)
    Timer {
        id: focusTimer
        interval: 120
        onTriggered: if (root.view === "tasks") taskInput.forceActiveFocus()
    }

    // Focus helpers — called from Bar.qml's ClockCard Connections.
    // Opening the popup lands on the calendar now; the input only
    // takes focus in the tasks view.
    function focusTaskInput() { if (view === "tasks") focusTimer.restart() }
    function clearTaskInput() { taskInput.text = "" }

    // `qs ipc call clockcard tasks [YYYY-MM-DD]` deep-link + reset to
    // the calendar whenever the popup closes
    Connections {
        target: Services.ClockCard
        function onTasksNonceChanged() {
            if (Services.ClockCard.tasksKey !== "")
                root.openTasksKey(Services.ClockCard.tasksKey)
        }
        function onOpenChanged() {
            if (!Services.ClockCard.open) root.view = "cal"
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        // ---------------- header: clock + date (+ pomodoro chip, Tasks entry) ----------------
        Item {
            width: parent.width
            height: 40

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                Text {
                    font.family: Services.Fonts.family
                    anchors.verticalCenter: parent.verticalCenter
                    text: Services.Time.time
                    font.pixelSize: 30
                    font.weight: Font.Light
                    color: Services.Colors.text
                }
                Text {
                    font.family: Services.Fonts.family
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.now.toLocaleDateString(Qt.locale(), "dddd, MMMM d")
                    font.pixelSize: 12
                    color: Services.Colors.textMuted
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Rectangle {
                    visible: Services.Pomodoro.running || Services.Pomodoro.phase !== "work"
                    anchors.verticalCenter: parent.verticalCenter
                    width: pomChipRow.implicitWidth + 18
                    height: 24
                    radius: 12
                    color: Services.Colors.surfaceContainerHighest

                    Row {
                        id: pomChipRow
                        anchors.centerIn: parent
                        spacing: 6

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 7; height: 7; radius: 4
                            color: Services.Colors.accent
                            opacity: Services.Pomodoro.running ? 1 : 0.45
                            Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast } }
                        }
                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: Services.Pomodoro.phaseLabel
                            font.pixelSize: 10
                            font.bold: true
                            color: Services.Colors.accent
                        }
                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: Services.Pomodoro.display
                            font.pixelSize: 11
                            font.bold: true
                            color: Services.Colors.text
                        }
                    }
                }

                // Tasks entry — the always-visible door to today's list
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: tasksChipRow.implicitWidth + 22
                    height: 30
                    radius: 15
                    visible: root.view === "cal"
                    color: tasksChipMa.containsMouse
                        ? Services.Colors.surfaceContainerHighest
                        : Services.Colors.surfaceContainerHigh
                    scale: tasksChipMa.pressed ? 0.95 : 1

                    Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                    Behavior on scale {
                        SpringAnimation {
                            spring: Services.Motion.popSpring
                            damping: Services.Motion.popDamping
                        }
                    }

                    Row {
                        id: tasksChipRow
                        anchors.centerIn: parent
                        spacing: 6

                        Widgets.MaterialIconSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            content: "checklist"
                            iconSize: 16
                            customColor: Services.Colors.accent
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Tasks"
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                        }

                        Rectangle {
                            visible: root.todayOpen > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(18, todayCount.implicitWidth + 10)
                            height: 18
                            radius: 9
                            color: Services.Colors.accent

                            Text {
                                id: todayCount
                                anchors.centerIn: parent
                                font.family: Services.Fonts.family
                                text: root.todayOpen
                                font.pixelSize: 10
                                font.bold: true
                                color: Services.Colors.primaryText
                            }
                        }
                    }

                    MouseArea {
                        id: tasksChipMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openTasksKey(root.todayKey)
                    }
                }
            }
        }

        // ---------------- body: two views, shared-axis slide ----------------
        Item {
            width: parent.width
            height: parent.height - 50

            // ============ CALENDAR VIEW ============
            Column {
                id: calendarView
                anchors.fill: parent
                spacing: 12
                opacity: root.view === "cal" ? 1 : 0
                x: root.view === "cal" ? 0 : -28
                visible: opacity > 0.01

                Behavior on opacity {
                    NumberAnimation {
                        duration: Services.Motion.effects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }
                Behavior on x {
                    NumberAnimation {
                        duration: Services.Motion.effects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }

                // ---------------- calendar card ----------------
                Rectangle {
                    width: parent.width
                    height: 284
                    radius: 28
                    color: Services.Colors.surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                          Services.Colors.outlineVariant.g,
                                          Services.Colors.outlineVariant.b, 0.35)

                    // Crossfade on month change (nav assigns opacity
                    // imperatively; no binding on purpose)
                    Item {
                        id: calBody
                        anchors.fill: parent
                        anchors.margins: 16

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Services.Motion.effectsFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.emphasizedDecelerate
                            }
                        }

                        function nav(dir) {
                            opacity = 0
                            navTimer.dir = dir
                            navTimer.restart()
                        }

                        Timer {
                            id: navTimer
                            property int dir: 1
                            interval: Services.Motion.effectsFast
                            onTriggered: {
                                cal.monthOffset += dir
                                calBody.opacity = 1
                            }
                        }

                        Column {
                            id: cal
                            width: parent.width
                            spacing: 8

                            property int monthOffset: 0
                            readonly property date firstOfMonth:
                                new Date(root.todayYear, root.todayMonth + monthOffset, 1)
                            readonly property int firstWeekday:
                                (firstOfMonth.getDay() + 6) % 7   // Monday-first
                            readonly property int daysInMonth:
                                new Date(firstOfMonth.getFullYear(), firstOfMonth.getMonth() + 1, 0).getDate()
                            readonly property string monthLabel:
                                firstOfMonth.toLocaleDateString(Qt.locale(), "MMMM yyyy")

                            // nav row: ‹ month › … Today chip when off-month
                            Item {
                                width: parent.width
                                height: 30

                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8

                                    Rectangle {
                                        width: 28; height: 28; radius: 14
                                        color: prevMa.containsMouse
                                            ? Services.Colors.surfaceContainerHighest
                                            : Services.Colors.surfaceContainer
                                        Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                                        Widgets.MaterialIconSymbol {
                                            anchors.centerIn: parent
                                            content: "chevron_left"
                                            iconSize: 19
                                            customColor: Services.Colors.text
                                        }
                                        MouseArea {
                                            id: prevMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: calBody.nav(-1)
                                        }
                                    }

                                    Text {
                                        font.family: Services.Fonts.family
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: cal.monthLabel
                                        font.pixelSize: 15
                                        font.bold: true
                                        color: Services.Colors.text
                                    }

                                    Rectangle {
                                        width: 28; height: 28; radius: 14
                                        color: nextMa.containsMouse
                                            ? Services.Colors.surfaceContainerHighest
                                            : Services.Colors.surfaceContainer
                                        Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                                        Widgets.MaterialIconSymbol {
                                            anchors.centerIn: parent
                                            content: "chevron_right"
                                            iconSize: 19
                                            customColor: Services.Colors.text
                                        }
                                        MouseArea {
                                            id: nextMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: calBody.nav(1)
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: cal.monthOffset !== 0
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: todayTxt.implicitWidth + 18
                                    height: 26
                                    radius: 13
                                    color: Services.Colors.surfaceContainerHighest
                                    Text {
                                        font.family: Services.Fonts.family
                                        id: todayTxt
                                        anchors.centerIn: parent
                                        text: "Today"
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Services.Colors.accent
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: calBody.nav(-cal.monthOffset)
                                    }
                                }
                            }

                            Row {
                                width: parent.width
                                Repeater {
                                    model: ["M", "T", "W", "T", "F", "S", "S"]
                                    delegate: Text {
                                        font.family: Services.Fonts.family
                                        width: cal.width / 7
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: Services.Colors.textMuted
                                    }
                                }
                            }

                            Grid {
                                width: parent.width
                                columns: 7

                                Repeater {
                                    model: cal.firstWeekday
                                    delegate: Item {
                                        width: cal.width / 7
                                        height: 38
                                    }
                                }
                                Repeater {
                                    model: cal.daysInMonth
                                    delegate: Item {
                                        width: cal.width / 7
                                        height: 38
                                        readonly property int dayNum: index + 1
                                        readonly property date cellDate:
                                            new Date(cal.firstOfMonth.getFullYear(),
                                                     cal.firstOfMonth.getMonth(), dayNum)
                                        readonly property bool isToday:
                                            cal.monthOffset === 0 && dayNum === root.todayDate
                                        // strictly ahead of today → opens that
                                        // day's tasks (the merged-tasks flow)
                                        readonly property bool isFuture:
                                            cellDate > new Date(root.todayYear,
                                                                 root.todayMonth,
                                                                 root.todayDate)
                                        readonly property bool hasTasks:
                                            root.tasksFor(root.keyOf(cellDate)).length > 0

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 32; height: 32; radius: 16
                                            color: isToday ? Services.Colors.accent
                                                : (isFuture && cellMa.containsMouse
                                                   ? Services.Colors.surfaceContainerHighest
                                                   : "transparent")
                                            Behavior on color {
                                                ColorAnimation {
                                                    duration: Services.Motion.effectsFast
                                                    easing.type: Easing.BezierSpline
                                                    easing.bezierCurve: Services.Motion.standardCurve
                                                }
                                            }

                                            // task dot for days with plans
                                            Rectangle {
                                                visible: hasTasks && !isToday
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottom: parent.bottom
                                                anchors.bottomMargin: 3
                                                width: 4; height: 4; radius: 2
                                                color: Services.Colors.accent
                                            }
                                        }
                                        Text {
                                            font.family: Services.Fonts.family
                                            anchors.centerIn: parent
                                            text: dayNum
                                            font.pixelSize: 12
                                            font.bold: isToday || (isFuture && hasTasks)
                                            color: isToday ? Services.Colors.primaryText
                                                : isFuture ? Services.Colors.text
                                                           : Services.Colors.textMuted
                                        }

                                        MouseArea {
                                            id: cellMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: isFuture
                                            cursorShape: isFuture ? Qt.PointingHandCursor
                                                                    : Qt.ArrowCursor
                                            onClicked: root.openTasksKey(root.keyOf(cellDate))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------------- weather + pomodoro row ----------------
                Row {
                    width: parent.width
                    height: parent.height - 296
                    spacing: 12

                    // animated weather strip
                    Rectangle {
                        width: 290
                        height: parent.height
                        radius: 20
                        color: Services.Colors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                              Services.Colors.outlineVariant.g,
                                              Services.Colors.outlineVariant.b, 0.35)

                        Item {
                            id: glyphBox
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: 34
                            height: 44

                            Item {
                                id: wxGlyph
                                x: 0
                                y: 8
                                width: 34
                                height: 34

                                // SVG weather icon (assets/<kind>.svg via
                                // Weather.iconName); the emoji glyph stays
                                // as the fallback if the SVG ever fails
                                Image {
                                    id: wxImg
                                    anchors.fill: parent
                                    source: Qt.resolvedUrl("../assets/" + Services.Weather.iconName + ".svg")
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    asynchronous: true
                                    cache: true
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: wxImg.status !== Image.Ready
                                    font.family: Services.Fonts.family
                                    text: Services.Weather.glyph
                                    color: Services.Colors.text
                                    font.pixelSize: 26
                                }

                                SequentialAnimation on y {
                                    loops: Animation.Infinite
                                    // paused with the popup closed — an
                                    // invisible card shouldn't tick forever
                                    running: Services.ClockCard.open
                                    NumberAnimation {
                                        to: 5
                                        duration: Services.Motion.emphasizedEnter
                                        easing.type: Easing.InOutSine
                                    }
                                    PauseAnimation { duration: Services.Motion.effectsSlow }
                                    NumberAnimation {
                                        to: 8
                                        duration: Services.Motion.emphasizedEnter
                                        easing.type: Easing.InOutSine
                                    }
                                    PauseAnimation { duration: Services.Motion.extraLong2 }
                                }
                            }
                        }

                        Column {
                            anchors.left: glyphBox.right
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                font.family: Services.Fonts.family
                                id: tempTxt
                                property real shown: Services.Weather.tempNum
                                Behavior on shown {
                                    NumberAnimation {
                                        duration: Services.Motion.medium3
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Services.Motion.standardDecelerate
                                    }
                                }
                                text: Services.Weather.ok ? Math.round(shown) + "°" : "—"
                                font.pixelSize: 22
                                font.bold: true
                                color: Services.Colors.text
                            }
                            Row {
                                spacing: 6

                                Widgets.LoadingIndicator {
                                    visible: !Services.Weather.ok
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 14
                                    running: !Services.Weather.ok
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.family: Services.Fonts.family
                                    width: 150
                                    elide: Text.ElideRight
                                    text: Services.Weather.ok ? Services.Weather.desc.trim() : "Loading…"
                                    font.pixelSize: 10
                                    color: Services.Colors.textMuted
                                }
                            }
                        }

                        Canvas {
                            id: wxCanvas
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 108
                            height: 52

                            property real t: 0
                            property string kind: Services.Weather.kind

                            onKindChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            Component.onCompleted: requestPaint()

                            function rgba(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

                            onPaint: {
                                const ctx = getContext("2d")
                                const w = width, h = height
                                ctx.clearRect(0, 0, w, h)
                                const time = t
                                const k = kind
                                const muted = Services.Colors.textMuted
                                const acc = Services.Colors.accent

                                if (k === "rain" || k === "thunder") {
                                    if (k === "thunder" && (time % 3) < 0.25) {
                                        ctx.fillStyle = rgba(acc, 0.10)
                                        ctx.fillRect(0, 0, w, h)
                                    }
                                    ctx.strokeStyle = rgba(muted, 0.8)
                                    ctx.lineWidth = 1.4
                                    for (let i = 0; i < 14; i++) {
                                        const speed = 55 + (i % 5) * 14
                                        const y = ((i * 13 + time * speed) % (h + 12)) - 12
                                        const x = (i * 17 + y * 0.3) % w
                                        ctx.beginPath()
                                        ctx.moveTo(x, y)
                                        ctx.lineTo(x - 2.5, y + 8)
                                        ctx.stroke()
                                    }
                                } else if (k === "snow") {
                                    ctx.fillStyle = rgba(muted, 0.85)
                                    for (let i = 0; i < 12; i++) {
                                        const y = ((i * 17 + time * (16 + (i % 4) * 6)) % (h + 8)) - 4
                                        const x = (((i * 23) % w) + Math.sin(time * 1.6 + i) * 6 + w) % w
                                        ctx.beginPath()
                                        ctx.arc(x, y, 1.6 + (i % 3) * 0.5, 0, Math.PI * 2)
                                        ctx.fill()
                                    }
                                } else if (k === "fog") {
                                    ctx.fillStyle = rgba(muted, 0.30)
                                    for (let i = 0; i < 3; i++) {
                                        const bw = 54
                                        let x = (i * 41 - time * 14) % (bw + w)
                                        if (x < 0) x += bw + w
                                        ctx.fillRect(x - bw, 8 + i * 14, bw, 6)
                                    }
                                } else if (k === "sun") {
                                    const cx = w / 2, cy = h / 2
                                    const pulse = 0.5 + 0.5 * Math.sin(time * 2.2)
                                    const r = 16 + pulse * 5
                                    const g = ctx.createRadialGradient(cx, cy, 2, cx, cy, r + 8)
                                    g.addColorStop(0, rgba(acc, 0.35 + pulse * 0.2))
                                    g.addColorStop(1, rgba(acc, 0))
                                    ctx.fillStyle = g
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                    ctx.arc(cx, cy, r + 8, 0, Math.PI * 2)
                                    ctx.fill()
                                } else {
                                    ctx.fillStyle = rgba(muted, 0.28)
                                    for (let i = 0; i < 3; i++) {
                                        const bw = 34 + i * 8
                                        let x = (i * 44 - time * (7 + i * 3)) % (bw + w)
                                        if (x < 0) x += bw + w
                                        ctx.beginPath()
                                        ctx.ellipse(x - bw, 14 + i * 12, bw, 7 + i, 0, 0, Math.PI * 2)
                                        ctx.fill()
                                    }
                                }
                            }

                            Timer {
                                interval: 66
                                running: Services.ClockCard.open && root.view === "cal"
                                repeat: true
                                onTriggered: { wxCanvas.t += 0.066; wxCanvas.requestPaint() }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.Weather.refresh()
                        }
                    }

                    // pomodoro
                    Rectangle {
                        width: parent.width - 302
                        height: parent.height
                        radius: 20
                        color: Services.Colors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                              Services.Colors.outlineVariant.g,
                                              Services.Colors.outlineVariant.b, 0.35)

                        Item {
                            id: ringBox
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: 64
                            height: 64

                            Canvas {
                                id: pomRing
                                anchors.fill: parent

                                property real frac: Services.Pomodoro.progress
                                Behavior on frac {
                                    NumberAnimation { duration: 1000; easing.type: Easing.Linear }
                                }
                                onFracChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                Component.onCompleted: requestPaint()

                                onPaint: {
                                    const ctx = getContext("2d")
                                    const w = width, h = height, cx = w / 2, cy = h / 2, r = w / 2 - 5
                                    ctx.clearRect(0, 0, w, h)

                                    ctx.beginPath()
                                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                    ctx.strokeStyle = Services.Colors.outlineVariant
                                    ctx.lineWidth = 5
                                    ctx.stroke()

                                    const f = Math.max(0, Math.min(1, frac))
                                    const start = -Math.PI / 2
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, r, start, start + f * Math.PI * 2)
                                    ctx.strokeStyle = Services.Colors.accent
                                    ctx.lineWidth = 5
                                    ctx.lineCap = "round"
                                    ctx.stroke()
                                }
                            }

                            Widgets.MaterialIconSymbol {
                                anchors.centerIn: parent
                                content: Services.Pomodoro.phase === "work" ? "target"
                                    : Services.Pomodoro.phase === "break" ? "coffee"
                                    : "nightlight"
                                iconSize: 20
                                customColor: Services.Colors.text
                            }
                        }

                        Column {
                            anchors.left: ringBox.right
                            anchors.leftMargin: 16
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Item {
                                width: parent.width
                                height: 14
                                readonly property int filled:
                                    Services.Pomodoro.phase === "longBreak"
                                        ? Services.Pomodoro.cyclesBeforeLongBreak
                                        : Services.Pomodoro.completedCycles
                                            % Services.Pomodoro.cyclesBeforeLongBreak

                                Text {
                                    font.family: Services.Fonts.family
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Services.Pomodoro.phaseLabel
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: Services.Colors.accent
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 4
                                    Repeater {
                                        model: Services.Pomodoro.cyclesBeforeLongBreak
                                        delegate: Rectangle {
                                            required property int index
                                            width: 6; height: 6; radius: 3
                                            color: index < parent.parent.filled
                                                ? Services.Colors.accent : Services.Colors.outlineVariant
                                        }
                                    }
                                }
                            }

                            Text {
                                font.family: Services.Fonts.family
                                text: Services.Pomodoro.display
                                font.pixelSize: 26
                                font.weight: Font.Light
                                color: Services.Colors.text
                            }

                            Row {
                                spacing: 8

                                Rectangle {
                                    width: 74; height: 28; radius: 14
                                    color: Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g,
                                                  Services.Colors.accent.b, startMa.containsMouse ? 0.28 : 0.18)
                                    scale: startMa.pressed ? 0.94 : 1

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Services.Motion.effectsFast
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Services.Motion.standardCurve
                                        }
                                    }
                                    Behavior on scale {
                                        SpringAnimation {
                                            spring: Services.Motion.popSpring
                                            damping: Services.Motion.popDamping
                                        }
                                    }
                                    Text {
                                        font.family: Services.Fonts.family
                                        anchors.centerIn: parent
                                        text: Services.Pomodoro.running ? "Pause" : "Start"
                                        font.pixelSize: 12
                                        font.bold: true
                                        color: Services.Colors.accent
                                    }
                                    MouseArea {
                                        id: startMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.Pomodoro.running
                                            ? Services.Pomodoro.pause() : Services.Pomodoro.start()
                                    }
                                }

                                Rectangle {
                                    width: 52; height: 28; radius: 14
                                    color: skipMa.containsMouse
                                        ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g,
                                                  Services.Colors.accent.b, 0.12)
                                        : Services.Colors.surfaceContainerHighest
                                    scale: skipMa.pressed ? 0.94 : 1

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Services.Motion.effectsFast
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Services.Motion.standardCurve
                                        }
                                    }
                                    Behavior on scale {
                                        SpringAnimation {
                                            spring: Services.Motion.popSpring
                                            damping: Services.Motion.popDamping
                                        }
                                    }
                                    Text {
                                        font.family: Services.Fonts.family
                                        anchors.centerIn: parent
                                        text: "Skip"
                                        font.pixelSize: 12
                                        color: Services.Colors.text
                                    }
                                    MouseArea {
                                        id: skipMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.Pomodoro.skip()
                                    }
                                }

                                Rectangle {
                                    width: 56; height: 28; radius: 14
                                    color: resetMa.containsMouse
                                        ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g,
                                                  Services.Colors.accent.b, 0.12)
                                        : Services.Colors.surfaceContainerHighest
                                    scale: resetMa.pressed ? 0.94 : 1

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Services.Motion.effectsFast
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Services.Motion.standardCurve
                                        }
                                    }
                                    Behavior on scale {
                                        SpringAnimation {
                                            spring: Services.Motion.popSpring
                                            damping: Services.Motion.popDamping
                                        }
                                    }
                                    Text {
                                        font.family: Services.Fonts.family
                                        anchors.centerIn: parent
                                        text: "Reset"
                                        font.pixelSize: 12
                                        color: Services.Colors.text
                                    }
                                    MouseArea {
                                        id: resetMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.Pomodoro.reset()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ============ TASKS VIEW ============
            Rectangle {
                id: tasksView
                anchors.fill: parent
                radius: 28
                color: Services.Colors.surfaceContainerHigh
                border.width: 1
                border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                      Services.Colors.outlineVariant.g,
                                      Services.Colors.outlineVariant.b, 0.35)
                opacity: root.view === "tasks" ? 1 : 0
                x: root.view === "tasks" ? 0 : 28
                visible: opacity > 0.01

                Behavior on opacity {
                    NumberAnimation {
                        duration: Services.Motion.effects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }
                Behavior on x {
                    NumberAnimation {
                        duration: Services.Motion.effects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }

                Column {
                    id: tasksHead
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 12

                    Row {
                        width: parent.width
                        height: 40
                        spacing: 12

                        Rectangle {
                            width: 36; height: 36; radius: 18
                            anchors.verticalCenter: parent.verticalCenter
                            color: backMa.containsMouse
                                ? Services.Colors.surfaceContainerHighest
                                : Services.Colors.surfaceContainer
                            scale: backMa.pressed ? 0.92 : 1

                            Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                            Behavior on scale {
                                SpringAnimation {
                                    spring: Services.Motion.popSpring
                                    damping: Services.Motion.popDamping
                                }
                            }

                            Widgets.MaterialIconSymbol {
                                anchors.centerIn: parent
                                content: "arrow_back"
                                iconSize: 20
                                customColor: Services.Colors.text
                            }

                            MouseArea {
                                id: backMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.goBack()
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Text {
                                font.family: Services.Fonts.family
                                text: "Tasks"
                                font.pixelSize: 18
                                font.bold: true
                                color: Services.Colors.text
                            }

                            Text {
                                font.family: Services.Fonts.family
                                text: root.selectedKey === root.todayKey
                                    ? "Today · " + root.selectedLabel
                                    : root.selectedLabel
                                font.pixelSize: 11
                                color: Services.Colors.textMuted
                            }
                        }

                        Rectangle {
                            visible: root.dayTasks.length > 0
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: countTxt.implicitWidth + 16
                            height: 22
                            radius: 11
                            color: Services.Colors.surfaceContainerHighest

                            Text {
                                font.family: Services.Fonts.family
                                id: countTxt
                                anchors.centerIn: parent
                                text: root.dayDone + "/" + root.dayTasks.length
                                font.pixelSize: 10
                                font.bold: true
                                color: Services.Colors.textMuted
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 40
                        radius: 20
                        color: Services.Colors.surfaceContainerHighest
                        border.width: 1.5
                        border.color: taskInput.activeFocus
                            ? Services.Colors.accent : "transparent"
                        Behavior on border.color { ColorAnimation { duration: Services.Motion.effectsFast } }

                        TextInput {
                            font.family: Services.Fonts.family
                            id: taskInput
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            clip: true
                            color: Services.Colors.text
                            font.pixelSize: 13
                            verticalAlignment: TextInput.AlignVCenter
                            onAccepted: {
                                Services.Tasks.addTask(text, root.selectedKey)
                                text = ""
                            }

                            Text {
                                font.family: Services.Fonts.family
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.selectedKey === root.todayKey
                                    ? "Add a task…"
                                    : "Add a task for " + root.selectedDate.toLocaleDateString(Qt.locale(), "MMM d") + "…"
                                font.pixelSize: 13
                                color: Services.Colors.textMuted
                                opacity: taskInput.text === "" ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast } }
                            }
                        }
                    }
                }

                ListView {
                    id: taskList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: tasksHead.bottom
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    anchors.topMargin: 8
                    anchors.bottomMargin: 16
                    clip: true
                    spacing: 4
                    model: root.dayTasks

                    // Adding a task while scrolled up must never hide it
                    property int prevCount: root.dayTasks.length
                    Connections {
                        target: Services.Tasks
                        function onItemsChanged() {
                            if (root.dayTasks.length > taskList.prevCount)
                                taskList.positionViewAtEnd()
                            taskList.prevCount = root.dayTasks.length
                        }
                    }

                    add: Transition {
                        NumberAnimation {
                            properties: "opacity"
                            from: 0
                            duration: Services.Motion.effectsFast
                        }
                        NumberAnimation {
                            properties: "x"
                            from: 24
                            duration: Services.Motion.effects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.emphasizedDecelerate
                        }
                    }
                    displaced: Transition {
                        NumberAnimation {
                            properties: "x,y"
                            duration: Services.Motion.effects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.emphasizedDecelerate
                        }
                    }

                    delegate: Rectangle {
                        id: del
                        required property var modelData

                        width: taskList.width
                        height: 36
                        radius: 18
                        color: hovMa.containsMouse ? Services.Colors.surfaceContainerHighest : "transparent"
                        Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }

                        Rectangle {
                            id: box
                            anchors.left: parent.left
                            anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 20; height: 20; radius: 6
                            color: modelData.done ? Services.Colors.accent : "transparent"
                            border.width: 1.5
                            border.color: modelData.done ? Services.Colors.accent
                                : (hovMa.containsMouse ? Services.Colors.accent : Services.Colors.textMuted)
                            Behavior on border.color { ColorAnimation { duration: Services.Motion.effectsFast } }

                            Widgets.MaterialIconSymbol {
                                anchors.centerIn: parent
                                visible: modelData.done
                                content: "check"
                                iconSize: 14
                                customColor: Services.Colors.primaryText
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Tasks.toggleTask(modelData.id)
                            }
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.left: box.right
                            anchors.leftMargin: 10
                            anchors.right: delX.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.text
                            font.pixelSize: 13
                            font.strikeout: modelData.done
                            elide: Text.ElideRight
                            color: modelData.done ? Services.Colors.textMuted : Services.Colors.text
                            Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                        }

                        Rectangle {
                            id: delX
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24; height: 24; radius: 12
                            color: delMa.containsMouse
                                ? Qt.rgba(Services.Colors.critical.r, Services.Colors.critical.g,
                                          Services.Colors.critical.b, 0.22)
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: Services.Motion.effectsFast } }
                            opacity: hovMa.containsMouse ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast } }

                            Widgets.MaterialIconSymbol {
                                anchors.centerIn: parent
                                content: "close"
                                iconSize: 15
                                customColor: Services.Colors.critical
                            }
                            MouseArea {
                                id: delMa
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Tasks.removeTask(modelData.id)
                            }
                        }

                        MouseArea {
                            id: hovMa
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                        }
                    }
                }

                Rectangle {
                    visible: taskList.contentHeight > taskList.height + 1
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    y: taskList.y + taskList.contentY * (taskList.height / taskList.contentHeight)
                    height: Math.max(20, taskList.height * (taskList.height / taskList.contentHeight))
                    width: 3
                    radius: 1.5
                    opacity: 0.5
                    color: Services.Colors.textMuted
                }

                Column {
                    visible: root.dayTasks.length === 0
                    anchors.centerIn: taskList
                    spacing: 10

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 64; height: 64; radius: 32
                        color: Services.Colors.surfaceContainerHighest

                        Widgets.MaterialIconSymbol {
                            anchors.centerIn: parent
                            content: "event_note"
                            iconSize: 30
                            customColor: Services.Colors.textMuted
                        }
                    }

                    Text {
                        font.family: Services.Fonts.family
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.selectedKey === root.todayKey
                            ? "Nothing yet — add one above"
                            : "Nothing planned for this day"
                        font.pixelSize: 12
                        color: Services.Colors.textMuted
                    }
                }
            }
        }
    }
}
