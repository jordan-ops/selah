import QtQuick
import QtQuick.Effects
import "../services" as Services

// The Selah mark.
//
// Every surface that shows the logo uses this one component, so the size,
// the halo and the colour treatment stay identical across the shell.
// The glyph itself lives in Services.Branding (path data + live theme
// colours), which is why a theme switch re-tints every mark at once.
Item {
    id: root

    // edge of the (square) box the glyph is fitted into; the artwork is
    // portrait 596x736 and keeps its aspect, so the drawn mark is a little
    // narrower than the box
    property real markSize: 48

    // halo strength, 0 = flat
    property real glow: 0

    property real markOpacity: 1

    implicitWidth: markSize
    implicitHeight: markSize

    // The halo is a blurred, slightly larger copy of the glyph sitting
    // BEHIND the crisp one. Qt 6.12's MultiEffect has no glow primitive
    // (shadowColor can fake one, but a zero-offset shadow of a mark is
    // just a darker copy) — so the blur is done here instead, with the
    // copy oversized so the blur has room and doesn't clip at the edges.
    Image {
        anchors.centerIn: parent
        width: parent.width * 1.35
        height: parent.height * 1.35
        source: Services.Branding.markSource
        fillMode: Image.PreserveAspectFit
        smooth: true
        visible: root.glow > 0
        opacity: root.glow * 0.75
        layer.enabled: root.glow > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 0.45
            blurMax: 24
        }
    }

    Image {
        id: glyph
        anchors.fill: parent
        source: Services.Branding.markSource
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: root.markOpacity
    }
}
