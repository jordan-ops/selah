// Ported from Nebula's customComponents/MaterialIconSymbol.qml (GPL-3.0) — module
// imports dropped (the kit now lives beside its users in widgets/) and
// answers to widgets/Colors + widgets/SettingsConfig, which speak the ported kit's
// palette/config names from this shell's theme and store.
import Quickshell
import QtQuick

CustomText{
    id: root
    property real iconSize: 16
    property real fill: 0

    // Variable icon fonts scale cleanest with Qt distance-field rendering
    // and unhinted outlines at regular weight rather than body-text hinting.
    renderType: Text.QtRendering
    weight: 400

    font {
        hintingPreference: Font.PreferNoHinting
        family: "Material Symbols Rounded"
        pixelSize: Math.round(iconSize)
        variableAxes: ({
            "FILL": root.fill,
            "GRAD": 0,
            "opsz": Math.max(20, Math.min(48, Math.round(root.iconSize)))
        })
    }
}
