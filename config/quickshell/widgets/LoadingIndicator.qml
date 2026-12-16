import QtQuick
import "../services" as Services

// M3 Expressive loading indicator — a shape that continuously morphs
// circle → squircle → triangle → circle while rotating, the M3E
// loading spec's signature move. One morph cycle ≈2.4s at spec speed,
// retimed by Motion.durationScale; with reduced motion (or running
// false) it settles to a static circle — no perpetual animation cost
// when the surface it sits on isn't loading anything.
//
// Drop-in usage: place it where the loading state is, bind
// `running` to the loading condition and size/color to taste.
Item {
    id: root

    property real size: 28
    property color indicatorColor: Services.Colors.accent
    property bool running: true

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    readonly property bool animating: running && visible && Services.Motion.motionOn

    // shape keyframes: 24 perimeter points each, unit radius
    readonly property var shapes: {
        const N = 24
        const circle = [], squircle = [], triangle = []
        for (let i = 0; i < N; i++) {
            const a = (i / N) * Math.PI * 2 - Math.PI / 2
            const c = Math.cos(a), s = Math.sin(a)
            circle.push([c * 0.5, s * 0.5])
            // superellipse n=4 (squircle)
            const p = 0.5
            squircle.push([Math.sign(c) * Math.pow(Math.abs(c), p) * 0.5,
                           Math.sign(s) * Math.pow(Math.abs(s), p) * 0.5])
        }
        // triangle: walk the 3 edges (corner-rounded by neighbour smoothing)
        const corners = []
        for (let k = 0; k < 3; k++) {
            const a = -Math.PI / 2 + k * (Math.PI * 2 / 3)
            corners.push([Math.cos(a) * 0.52, Math.sin(a) * 0.52])
        }
        for (let i = 0; i < N; i++) {
            const t = (i / N) * 3
            const e = Math.floor(t) % 3
            const f = t - Math.floor(t)
            const A = corners[e], B = corners[(e + 1) % 3]
            triangle.push([A[0] + (B[0] - A[0]) * f, A[1] + (B[1] - A[1]) * f])
        }
        for (let pass = 0; pass < 2; pass++) {
            const src = triangle.slice()
            for (let i = 0; i < N; i++) {
                const prev = src[(i + N - 1) % N], next = src[(i + 1) % N]
                triangle[i] = [(src[i][0] * 2 + prev[0] + next[0]) / 4,
                               (src[i][1] * 2 + prev[1] + next[1]) / 4]
            }
        }
        return [circle, squircle, triangle]
    }

    property real phase: 0
    NumberAnimation on phase {
        from: 0; to: 1
        duration: Math.max(1, Math.round(2400 * Services.Motion.durationScale))
        loops: Animation.Infinite
        running: root.animating
    }
    onPhaseChanged: canvas.requestPaint()
    onIndicatorColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
    Component.onCompleted: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent

        onPaint: {
            const ctx = getContext("2d")
            const w = width, h = height
            ctx.reset()
            ctx.clearRect(0, 0, w, h)
            if (w <= 0 || h <= 0) return

            const sh = root.shapes
            const seg = 1 / 3
            const ph = root.animating ? root.phase : 0
            const idx = Math.min(2, Math.floor(ph / seg))
            const f0 = (ph - idx * seg) / seg
            // ease the morph hold-and-move: slow at the shapes, swift between
            const f = f0 * f0 * (3 - 2 * f0)
            const A = sh[idx], B = sh[(idx + 1) % 3]
            const rot = ph * Math.PI * 2
            const cr = Math.cos(rot), sr = Math.sin(rot)
            const cx = w / 2, cy = h / 2
            const R = Math.min(w, h)

            ctx.beginPath()
            for (let i = 0; i < A.length; i++) {
                let x = A[i][0] + (B[i][0] - A[i][0]) * f
                let y = A[i][1] + (B[i][1] - A[i][1]) * f
                const rx = x * cr - y * sr
                const ry = x * sr + y * cr
                const px = cx + rx * R, py = cy + ry * R
                if (i === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py)
            }
            ctx.closePath()
            ctx.fillStyle = root.indicatorColor
            ctx.fill()
        }
    }
}
