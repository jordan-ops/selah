import Quickshell
import Quickshell.Io
import QtQuick
import "aether"
import "bar"
import "widgets"
import "services" as Services

ShellRoot{
    id: root

    // Bar visibility — SUPER+H via `qs ipc call bar toggle`.
    // Lives up here (not in Bar.qml) so there is exactly ONE handler and
    // ONE flag: a handler inside the Variants would be cloned per screen
    // and toggle would fire once per bar. Session-only: a quickshell
    // restart shows the bar again. Hiding the PanelWindow unmaps its
    // layer surface, so Hyprland drops the exclusive zone with it and
    // windows reflow into the freed strip. Hiding ALSO closes any open
    // pill panel + the tray chevron (nothing on an unmapped surface can
    // receive its click-away or Escape), while asking for a panel while
    // hidden unhides the bar again — see the Connections and
    // onPanelOpenChanged in Bar.qml.
    property bool barVisible: true

    IpcHandler {
        target: "bar"
        // "unhide", not "show": the qs CLI reserves `show` for its own
        // listing subcommand — `qs ipc call bar show` never reaches us.
        function unhide(): void { root.barVisible = true }
        function hide(): void { root.barVisible = false }
        function toggle(): void { root.barVisible = !root.barVisible }
    }

    Background{}
    // The widget layer (widgets/) — Settings ▸ Widgets, or `qs ipc call widgets edit`
    // for arrange mode. active = the master switch (SettingsConfig.widgets
    // blob, fed by the flat widgets.* store keys the settings app writes);
    // visible drops the surface during GameMode, the same quiet-gate the
    // bar's decorations use. Tearing the Loader down also kills the layer
    // surface, the IPC handler and every widget timer, so "off" costs zero.
    Loader {
        active: SettingsConfig.widgets.showWidgets ?? true
        onActiveChanged: if (!active) {
            GlobalStates.widgetEditMode = false
            GlobalStates.widgetTextFocus = false
            GlobalStates.desktopCursorActive = false
        }
        sourceComponent: WidgetScreen {
            visible: !Services.GameMode.enabled
        }
    }
    Bar{ barVisible: root.barVisible; onUnhideRequested: root.barVisible = true }
    TuckTabs{}         // stash strip on the screen edge — qs ipc call tuck tuck (SUPER+T)
    LockScreen{}
    FlipClock{}      // flip clock screensaver — idle / `qs ipc call screensaver launch` (style: flip)
    RepoUpdatePopup{}   // "a new deploy is ready" dialog — qs ipc call updates status
    // ThemeFlip disabled: its fullscreen frozen-frame overlay read as a blank
    // panel during switches. File kept for reference; re-add here to restore.
    CheatSheet{}     // keybinding cheat sheet — qs ipc call cheatsheet toggle (SUPER + /)
    // Overview now lives INSIDE the bar pill (mode "overview" in Bar.qml,
    // content bar/OverviewPanel.qml) — the pill itself morphs into the
    // filmstrip on SUPER+TAB. The old standalone Overview.qml window is gone.
    Carousel{}       // 3D carousel switcher — qs ipc call carousel toggle (SUPER + G)
    AetherPicker{}   // aether theme generator — qs ipc call aether toggle
    QrcodePopup{}    // Wi-Fi join QR — qs ipc call qrcode toggle
    // Polkit prompt merged into the bar (pill "polkit" mode in Bar.qml,
    // like the launcher) — PolkitDialog.qml deprecated, kept as reference.
    // MediaBar{}
    // NotificationBar {}
    // Motion tokens (Material 3 Expressive durations/beziers/springs): services/Motion.qml
}
