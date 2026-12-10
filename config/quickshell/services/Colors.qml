pragma Singleton
import Quickshell
import QtQuick
// Palette is shadowed as a bare name by QtQuick's `Palette` value type
// (QQuickPalette), which resolves to a property-less wrapper instead of
// this directory's singleton — so the delegation below goes through an
// explicit directory import (`Svc.Palette`), the same resolution path
// `Services.Palette` takes from outside.
import "." as Svc

// The shell's colour API — every surface binds Services.Colors.*.
//
// Raw tokens (background/surface/accent/text/…) come from
// services/Palette.qml, the typed data layer that owns the colors.json
// FileView and the qtc/md3 blocks. This file layers the derived roles on
// top — WCAG contrast floors, the solid-accent-with-text surface, the
// transparency-aware panel — and keeps every historical name (md3,
// text_muted, ensureContrast, contrastAgainst) so no consumer changes:
// the API is the contract, Palette is the plumbing.
Singleton {
    id: root

    // raw tokens — delegated to Palette (same names and values as the
    // pre-Phase-C file; Palette just reads the file now)
    readonly property color background: Svc.Palette.background
    readonly property color surface:     Svc.Palette.surface
    readonly property color surfaceAlt:  Svc.Palette.surfaceAlt
    readonly property color accent:      Svc.Palette.accent
    readonly property color text:        Svc.Palette.text
    readonly property color critical:    Svc.Palette.critical
    readonly property color low:         Svc.Palette.low
    readonly property color warning:     Svc.Palette.warning

    // historical md3 block — widgets/Colors.qml reads md3.surface_variant /
    // md3.on_surface_variant / md3.secondary_container off this
    readonly property var md3: Svc.Palette.md3

    // on_surface_variant is tuned for M3's surface_variant chip, not this
    // shell's near-black `background` — matte-black ships #333333 on
    // #121212, which turned every muted label invisible (cheatsheet
    // comments, settings sidebar, row descriptions). Floor muted text at
    // ~3:1 against the background: lift dark-on-dark toward white,
    // darken light-on-light toward black, keep the theme's hue otherwise.
    readonly property color textMuted: root.ensureContrast(Svc.Palette.textMuted, 3.0)

    // SOLID ACCENT SURFACES THAT CARRY TEXT — the launcher's selection
    // pill, the delete-confirm buttons, text-selection highlights. A
    // theme is free to derive primary == on_background — kanagawa
    // ships #dcd7ba for BOTH — which paints the label in exactly the
    // highlight's color and the text vanishes. This is the accent with
    // its hue kept, shifted toward black or white (whichever reaches
    // the floor in the fewer steps) until `text` sits on it at >= 4.5:1
    // — WCAG AA for the normal-size launcher names. Themes where the
    // label already clears the floor get the raw accent back,
    // byte-identical. Decorative accents (dots, rails, OSD fills) that
    // carry NO text keep plain `accent`.
    readonly property color accentSurface: root.contrastAgainst(
        accent, text, 4.5)

    // ── M3 ROLE LAYER (Nebula contract, ported 2026-12) ──────────────
    // Nebula speaks Material 3 role names (primary, surfaceContainerHigh,
    // outlineVariant…, ~35 of them). widgets/Colors.qml has answered those
    // names for the widget layer since the port; these bindings give the
    // SAME answers shell-wide so bar/settings/popups can speak M3 too.
    // Derivations mirror widgets/Colors.qml exactly (elevation lifts the
    // background toward the text, secondary/tertiary stay inside the
    // palette, every *Text ink is WCAG-floored against its own surface) —
    // one palette, two facades, no drift.
    readonly property color primary:          accent
    readonly property color primaryText:      root.contrastAgainst(text, accent, 4.5)
    readonly property color primaryContainer: root.mix(accent, background, 0.74)
    readonly property color primaryContainerText:
        root.contrastAgainst(text, primaryContainer, 4.5)

    readonly property color secondary:          root.mix(text, accent, 0.45)
    readonly property color secondaryText:      root.contrastAgainst(text, secondary, 4.5)
    readonly property color secondaryContainer: root.mix(secondary, background, 0.72)
    readonly property color secondaryContainerText:
        root.contrastAgainst(text, secondaryContainer, 4.5)

    readonly property color tertiary:          root.mix(accent, background, 0.45)
    readonly property color tertiaryText:      root.contrastAgainst(text, tertiary, 4.5)
    readonly property color tertiaryContainer: root.mix(tertiary, background, 0.72)
    readonly property color tertiaryContainerText:
        root.contrastAgainst(text, tertiaryContainer, 4.5)

    readonly property color error:          critical
    readonly property color errorText:      root.contrastAgainst(text, critical, 4.5)
    readonly property color errorContainer: root.mix(critical, background, 0.76)
    readonly property color errorContainerText:
        root.contrastAgainst(text, errorContainer, 4.5)

    // elevation ladder — base stays `background` (the shell's real
    // surface); steps lift toward the text, never toward white, so the
    // palette's cast survives the ramp. surfaceContainerLowest drops
    // below the base (mix toward black) exactly like Nebula's ramp.
    readonly property color surfaceDim:                root.mix(background, Qt.rgba(0,0,0,1), 0.15)
    readonly property color surfaceBright:             root.mix(background, text, 0.12)
    readonly property color surfaceContainerLowest:    root.mix(background, Qt.rgba(0,0,0,1), 0.10)
    readonly property color surfaceContainerLow:      root.mix(background, text, 0.03)
    readonly property color surfaceContainer:          root.mix(background, text, 0.06)
    readonly property color surfaceContainerHigh:      root.mix(background, text, 0.10)
    readonly property color surfaceContainerHighest:   root.mix(background, text, 0.15)

    readonly property color surfaceVariant:
        Svc.Palette.md3.surface_variant || surface
    readonly property color surfaceVariantText: root.ensureContrast(
        Svc.Palette.md3.on_surface_variant || textMuted, 3.0)

    readonly property color outline:        low
    readonly property color outlineVariant: root.mix(low, background, 0.55)

    readonly property color shadow: Qt.rgba(0, 0, 0, 1)
    readonly property color scrim:  Qt.rgba(0, 0, 0, 1)

    readonly property color inverseSurface:     root.mix(text, background, 0.88)
    readonly property color inverseSurfaceText: root.contrastAgainst(
        background, inverseSurface, 4.5)
    readonly property color inversePrimary:     root.mix(accent, text, 0.4)

    // linear blend — t = 0 → a, t = 1 → b (alpha rides `a`; every caller
    // passes opaque tokens, so the ramp never introduces transparency)
    function mix(a: color, b: color, t: real): color {
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, a.a)
    }

    // ink for an M3 surface — the theme's `text`, hue-shifted only if it
    // misses 4.5:1 on `bg` (same guarantee accentSurface gives the accent)
    function on(bg: color): color {
        return contrastAgainst(text, bg, 4.5)
    }

    // c shifted toward white or black until it clears `min` against
    // `bg` (WCAG relative-luminance ratio). Both directions are tried
    // and the smaller step wins: on a near-black bg only lightening
    // can reach the floor (darkening caps at bg/0.05), so choosing by
    // fg-vs-bg side would pick the dead end.
    function contrastAgainst(c: color, bg: color, min: real): color {
        const relLum = (x) => {
            const lin = (v) => v <= 0.04045 ? v / 12.92
                                             : Math.pow((v + 0.055) / 1.055, 2.4)
            return 0.2126 * lin(x.r) + 0.7152 * lin(x.g) + 0.0722 * lin(x.b)
        }
        const ratio = (a, b) => {
            const la = relLum(a), lb = relLum(b)
            return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
        }
        if (ratio(c, bg) >= min)
            return c
        const seek = (target) => {
            for (let t = 0.05; t <= 1.0001; t += 0.05) {
                const mixed = Qt.rgba(c.r + (target.r - c.r) * t,
                                      c.g + (target.g - c.g) * t,
                                      c.b + (target.b - c.b) * t, c.a)
                if (ratio(mixed, bg) >= min)
                    return { t: t, color: mixed }
            }
            return null
        }
        const up = seek(Qt.rgba(1, 1, 1, c.a))
        const down = seek(Qt.rgba(0, 0, 0, c.a))
        if (up && down)
            return up.t <= down.t ? up.color : down.color
        if (up) return up.color
        if (down) return down.color
        return c   // unreachable floor (background sits at ~0 contrast)
    }

    // historical name — textMuted floors against the shell background;
    // same machinery as contrastAgainst with `bg` pinned to it
    function ensureContrast(c: color, min: real): color {
        return contrastAgainst(c, root.background, min)
    }

    // alias — several components call Services.Colors.text_muted
    // (snake_case) while the property above is textMuted; without
    // this those bindings resolve to undefined and render transparent.
    readonly property color text_muted:  textMuted

    // Panel fill for surfaces that should let the wallpaper through —
    // the bar pill, control center, settings window and aether picker.
    // Same RGB as `background`, alpha from the "appearance.transparency"
    // choice (0/15/30/45 percent clear; 0 = pixel-identical to plain
    // background). TEXT and glyph roles must keep the opaque
    // `background` — a half-transparent label reads as broken type.
    readonly property color panel: {
        const raw = Settings.values["appearance.transparency"]
        const n = parseInt(raw === undefined || raw === null ? "0" : String(raw), 10)
        const t = isNaN(n) ? 0 : Math.max(0, Math.min(100, n))
        return Qt.rgba(background.r, background.g, background.b, 1 - t / 100)
    }
}
