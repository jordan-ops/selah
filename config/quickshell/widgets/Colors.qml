pragma Singleton
import Quickshell
import QtQuick
import "../services" as Services

// Palette bridge for the ported Nebula widgets (Nebula shell, GPL-3.0).
//
// The ported files speak upstream's Material-3 role names — Colors.primary,
// Colors.surfaceContainerHigh, Colors.tertiary… (~1,700 bindings). Instead of
// rewriting every one, this singleton ANSWERS those names from our own live
// palette (services/Colors.qml, which already tracks every theme switch):
// the eight md3 roles our generated colors.json carries map straight across,
// and the rest are derived HERE, inside the palette — elevation steps lift
// the background toward the cream text (never toward white), secondary and
// tertiary are accent/cream/background mixes (no hue rotation off-hue), and
// every *Text/on-role is picked by WCAG contrast between our own two
// endpoints, so no widget prints a colour the rest of the shell lacks.
Singleton {
    id: root

    // ── colour maths ──────────────────────────────────────────────────
    function _hex(r, g, b) {
        const h = v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, "0")
        return "#" + h(r) + h(g) + h(b)
    }

    // Accepts "#rgb", "#rrggbb", "#aarrggbb" or a QML colour — returns
    // [r, g, b] (0-255) or the input untouched when it can't parse.
    function _rgb(c) {
        const s = String(c)
        if (s.length < 4 || s[0] !== "#") return null
        let x = s.slice(1)
        if (x.length === 3) x = x[0] + x[0] + x[1] + x[1] + x[2] + x[2]
        if (x.length !== 6 && x.length !== 8) return null
        const n = parseInt(x, 16)
        if (isNaN(n)) return null
        if (x.length === 8) return [(n >>> 16) & 255, (n >>> 8) & 255, n & 255]
        return [(n >>> 16) & 255, (n >>> 8) & 255, n & 255]
    }

    // blend two colours: t = 0 → a, t = 1 → b
    function mix(a, b, t) {
        const ra = _rgb(a), rb = _rgb(b)
        if (!ra || !rb) return a
        return _hex(ra[0] + (rb[0] - ra[0]) * t,
                    ra[1] + (rb[1] - ra[1]) * t,
                    ra[2] + (rb[2] - ra[2]) * t)
    }

    // rotate hue by degrees, keeping saturation/lightness
    function hueShift(c, deg) {
        const r = _rgb(c)
        if (!r) return c
        const rr = r[0] / 255, gg = r[1] / 255, bb = r[2] / 255
        const mx = Math.max(rr, gg, bb), mn = Math.min(rr, gg, bb)
        let h = 0
        const l = (mx + mn) / 2
        const d = mx - mn
        let s = 0
        if (d > 0.0001) {
            s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
            if (mx === rr) h = ((gg - bb) / d + (gg < bb ? 6 : 0))
            else if (mx === gg) h = (bb - rr) / d + 2
            else h = (rr - gg) / d + 4
            h /= 6
        }
        h = (h + deg / 360 + 1) % 1
        // hsl → rgb
        const hue2 = (p, q, t) => {
            if (t < 0) t += 1
            if (t > 1) t -= 1
            if (t < 1 / 6) return p + (q - p) * 6 * t
            if (t < 1 / 2) return q
            if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6
            return p
        }
        const q = l < 0.5 ? l * (1 + s) : l + s - l * s
        const p = 2 * l - q
        return _hex(hue2(p, q, h + 1 / 3) * 255, hue2(p, q, h) * 255, hue2(p, q, h - 1 / 3) * 255)
    }

    // WCAG contrast between our two palette endpoints first, then falls back
    // to contrastAgainst (hue-preserving step toward white/black) if neither
    // endpoint clears 4.5:1 on bg (matches services/Colors.qml).
    function on(bg) {
        const r = _rgb(bg)
        if (!r) return String(_text)
        const lin = v => {
            v /= 255
            return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        }
        const lumOf = c => 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])
        const lum = lumOf(r)
        const ratio = (a, b) => (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
        const cream = lumOf(_rgb(_text))
        const dark = lumOf(_rgb(_bg))
        const rCream = ratio(cream, lum)
        const rDark = ratio(dark, lum)
        const best = rCream >= rDark ? _text : _bg
        if (Math.max(rCream, rDark) >= 4.5) return String(best)
        return String(Services.Colors.contrastAgainst(best, bg, 4.5))
    }

    // ── our live palette ──────────────────────────────────────────────
    readonly property color _bg:       Services.Colors.background
    readonly property color _text:     Services.Colors.text
    readonly property color _accent:   Services.Colors.accent
    readonly property color _err:      Services.Colors.critical
    readonly property color _outline:  Services.Colors.low
    readonly property color _variant:  Services.Colors.md3.surface_variant     || Services.Colors.surface
    readonly property color _variantOn: Services.Colors.md3.on_surface_variant || Services.Colors.textMuted
    readonly property color _sel:      Services.Colors.md3.secondary_container || Services.Colors.surfaceAlt

    // ── M3 roles ──────────────────────────────────────────────────────
    readonly property string primary:   String(_accent)
    readonly property string primaryText: on(String(_accent))

    readonly property string surface:  mix(String(_bg), String(_text), 0.05)
    readonly property string surfaceText: String(_text)
    readonly property string surfaceVariant: String(_variant)
    readonly property string surfaceVariantText: String(Services.Colors.surfaceVariantText)

    // elevation: every step lifts the background toward our cream text,
    // never toward pure white — the ramp keeps the palette's warm green
    // cast instead of drifting to neutral grey
    readonly property string surfaceContainerLowest: mix(String(_bg), "#000000", 0.10)
    readonly property string surfaceContainerLow:     mix(String(_bg), String(_text), 0.03)
    readonly property string surfaceContainer:        mix(String(_bg), String(_text), 0.06)
    readonly property string surfaceContainerHigh:    mix(String(_bg), String(_text), 0.10)
    readonly property string surfaceContainerHighest: mix(String(_bg), String(_text), 0.15)
    readonly property string surfaceDim:    mix(String(_bg), "#000000", 0.15)
    readonly property string surfaceBright: mix(String(_bg), String(_text), 0.12)

    readonly property string outline:        String(_outline)
    readonly property string outlineVariant: mix(String(_outline), String(_bg), 0.55)

    // secondary / tertiary stay INSIDE the palette instead of hue-rotating
    // the accent (a +30° shift landed on cyan against a green-cream shell):
    // secondary = cream leaning into the sage accent (the chart's warm
    // track), tertiary = accent sunk toward the background (its deep track)
    readonly property string secondary:          mix(String(_text), String(_accent), 0.45)
    readonly property string secondaryText:      on(mix(String(_text), String(_accent), 0.45))
    readonly property string secondaryContainer: mix(mix(String(_text), String(_accent), 0.45), String(_bg), 0.72)
    readonly property string secondaryContainerText: on(mix(mix(String(_text), String(_accent), 0.45), String(_bg), 0.72))

    readonly property string tertiary:          mix(String(_accent), String(_bg), 0.45)
    readonly property string tertiaryText:      on(mix(String(_accent), String(_bg), 0.45))
    readonly property string tertiaryContainer: mix(mix(String(_accent), String(_bg), 0.45), String(_bg), 0.72)
    readonly property string tertiaryContainerText: on(mix(mix(String(_accent), String(_bg), 0.45), String(_bg), 0.72))

    readonly property string primaryContainer: mix(String(_accent), String(_bg), 0.74)
    readonly property string primaryContainerText: on(mix(String(_accent), String(_bg), 0.74))

    readonly property string error:          String(_err)
    readonly property string errorText:      on(String(_err))
    readonly property string errorContainer: mix(String(_err), String(_bg), 0.76)
    readonly property string errorContainerText: on(mix(String(_err), String(_bg), 0.76))

    readonly property string shadow: "#000000"
    readonly property string scrim:  "#000000"

    readonly property string inverseSurface:     mix(String(_text), String(_bg), 0.88)
    readonly property string inverseSurfaceText:  on(mix(String(_text), String(_bg), 0.88))
    readonly property string inversePrimary:      mix(String(_accent), String(_text), 0.4)

    // Belt and braces for kit files that read roles we don't model above.
    readonly property string primaryInverse: inverseSurface
    readonly property string background: String(_bg)
}
