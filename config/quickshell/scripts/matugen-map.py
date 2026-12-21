#!/usr/bin/env python3
"""Map a matugen JSON scheme onto a Selah theme's colors.toml keys.

Replaces the `aether --extract-palette` + `aether --show-variables`
pair in the apply pipeline: matugen (Material Colour Utilities,
tonal-spot by default) does the extraction and role mapping, this
script renames its output onto the exact flat key set every
existing theme carries, so toml2colors.py / global-theme.py /
switch-theme.sh consume the result unchanged.

Role map (matugen -> colors.toml):
  background        <- surface            (the canvas the shell paints)
  bg                <- surface
  dark_bg           <- surface_dim
  darker_bg         <- surface_container_lowest
  lighter_bg        <- surface_container_high
  selection         <- surface_container_highest
  selection_background <- primary
  selection_foreground <- on_primary
  foreground/fg     <- on_background
  bright_fg         <- on_background
  light_fg          <- on_surface_variant
  dark_fg           <- outline
  muted             <- on_surface_variant
  accent            <- primary
  blue              <- primary
  bright_blue       <- primary_fixed
  cyan              <- tertiary
  bright_cyan       <- tertiary_fixed
  green             <- secondary
  bright_green      <- secondary_fixed
  magenta           <- tertiary_container (tonal neighbour of primary)
  bright_magenta    <- tertiary_fixed_dim
  red               <- error
  bright_red        <- error_container
  orange            <- on_error_container's container sibling (error)
  brown             <- on_surface_variant at lower chroma (tertiary)
  yellow            <- tertiary_fixed
  bright_yellow     <- tertiary_fixed
  cursor            <- on_background
  color0..15        <- matugen base16 (base00..base0f, "dark" variant)

Usage: matugen-map.py <matugen.json> <colors.toml-out> [--light]
"""
import json
import sys
from pathlib import Path


def dark(doc, key, mode="dark"):
    """matugen nests each role as {dark:{color}, light:{color}, default:{...}}."""
    entry = doc.get("colors", {}).get(key)
    if isinstance(entry, dict):
        variant = entry.get(mode) or entry.get("default") or {}
        c = variant.get("color")
        if isinstance(c, str) and c:
            return c
    raise SystemExit(f"matugen-map: missing colour '{key}' in scheme")


def _hex_to_hls(hx):
    import colorsys
    r, g, b = (int(hx[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return colorsys.rgb_to_hls(r, g, b)


def _hls_to_hex(h, l, s):
    import colorsys
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return "#%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))


def tonal(doc, hue_shift, lightness, sat_floor=0.45, mode="dark"):
    """A colour from the SOURCE colour's tonal ramp at a fixed lightness.

    Matugen's role colours (primary #ffb4a3 etc.) are deliberately
    pastel-washed for Material surfaces; a desktop accent needs the
    saturated end of the same hue family, which is what Aether's
    palettes emit. `hue_shift` rotates the source hue (0 = the
    wallpaper's own dominant hue, ~0.33 = a complementary-ish red
    family for the error slot, so `red` stops being a constant
    Material error red on every theme). `sat_floor` guarantees a
    minimum punch even on grey wallpapers.
    """
    src = dark(doc, "source_color", mode)
    h, _l, s = _hex_to_hls(src)
    h = (h + hue_shift) % 1.0
    s = max(s, sat_floor)
    return _hls_to_hex(h, lightness, s)


def base16(doc, idx, mode="dark"):
    key = f"base{idx:02x}"
    entry = doc.get("base16", {}).get(key)
    if isinstance(entry, dict):
        variant = entry.get(mode) or entry.get("default") or {}
        c = variant.get("color")
        if isinstance(c, str) and c:
            return c
    raise SystemExit(f"matugen-map: missing base16 '{key}' in scheme")


def load_scheme(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def build_pairs(doc, mode="dark"):
    def c(key):
        return dark(doc, key, mode)

    pairs = [
        ("mode", "light" if mode == "light" else "dark"),
        ("background", c("surface")),
        ("bg", c("surface")),
        ("dark_bg", c("surface_dim")),
        ("darker_bg", c("surface_container_lowest")),
        ("lighter_bg", c("surface_container_high")),
        ("selection", c("surface_container_highest")),
        ("selection_background", c("primary")),
        ("selection_foreground", c("on_primary")),
        ("foreground", c("on_background")),
        ("fg", c("on_background")),
        ("bright_fg", c("on_background")),
        ("light_fg", c("on_surface_variant")),
        ("dark_fg", c("outline")),
        ("muted", c("on_surface_variant")),
        ("accent", tonal(doc, 0.0, 0.62)),
        ("blue", tonal(doc, 0.0, 0.68)),
        ("bright_blue", tonal(doc, 0.0, 0.78)),
        ("cyan", c("tertiary")),
        ("bright_cyan", c("tertiary_fixed")),
        ("green", c("secondary")),
        ("bright_green", c("secondary_fixed")),
        ("magenta", tonal(doc, 0.08, 0.66)),
        ("bright_magenta", tonal(doc, 0.08, 0.76)),
        ("red", tonal(doc, -0.03, 0.62)),
        ("bright_red", tonal(doc, -0.03, 0.72)),
        ("orange", tonal(doc, -0.06, 0.66)),
        ("yellow", c("tertiary_fixed")),
        ("bright_yellow", c("tertiary_fixed")),
        ("brown", c("outline")),
        ("cursor", c("on_background")),
    ]
    # ANSI slots straight from the scheme's own base16 block.
    for i in range(16):
        pairs.append((f"color{i}", base16(doc, i, mode)))
    return pairs


def pairs_from_palette(colors, mode="dark"):
    """16 adjusted palette colours -> the same flat keys build_pairs emits.

    The picker's editor edits a 16-colour palette (matugen base16
    order); when adjustments are in play there is no scheme JSON to
    map, so roles derive from palette positions, mirroring
    build_pairs' sources as closely as positional data allows:
    surfaces ramp from color0, text from color7/15, accent from the
    most saturated mid-tone slot's hue family.
    """
    cols = [str(c).lower() for c in colors[:16]]
    if len(cols) < 16:
        raise SystemExit(f"matugen-map: palette has {len(cols)} colours, need 16")

    def ramp_tonal(idx, lightness, hue_shift=0.0):
        h, _l, s = _hex_to_hls(cols[idx])
        return _hls_to_hex((h + hue_shift) % 1.0, lightness, max(s, 0.45))

    return [
        ("mode", "light" if mode == "light" else "dark"),
        ("background", cols[0]),
        ("bg", cols[0]),
        ("dark_bg", cols[0]),
        ("darker_bg", cols[0]),
        ("lighter_bg", cols[8]),
        ("selection", cols[8]),
        ("selection_background", cols[4]),
        ("selection_foreground", cols[0] if mode == "dark" else cols[15]),
        ("foreground", cols[7]),
        ("fg", cols[7]),
        ("bright_fg", cols[15]),
        ("light_fg", cols[7]),
        ("dark_fg", cols[8]),
        ("muted", cols[8]),
        ("accent", ramp_tonal(4, 0.62)),
        ("blue", ramp_tonal(4, 0.68)),
        ("bright_blue", ramp_tonal(4, 0.78)),
        ("cyan", cols[6]),
        ("bright_cyan", cols[14]),
        ("green", cols[2]),
        ("bright_green", cols[10]),
        ("magenta", ramp_tonal(5, 0.66)),
        ("bright_magenta", ramp_tonal(5, 0.76)),
        ("red", ramp_tonal(1, 0.62)),
        ("bright_red", ramp_tonal(1, 0.72)),
        ("orange", ramp_tonal(3, 0.66)),
        ("yellow", cols[3]),
        ("bright_yellow", cols[11]),
        ("brown", cols[8]),
        ("cursor", cols[7]),
    ] + [(f"color{i}", cols[i]) for i in range(16)]


def main():
    if len(sys.argv) < 3:
        sys.exit("usage: matugen-map.py <matugen.json> <colors.toml-out> [--light]"
                 " | matugen-map.py --scheme <matugen.json> [--light]  (JSON to stdout)"
                 " | matugen-map.py --from-palette <palette.json> <out.toml> [--mode dark|light]")
    mode = "light" if "--light" in sys.argv[3:] else "dark"
    if "--mode" in sys.argv:
        i = sys.argv.index("--mode")
        if i + 1 < len(sys.argv):
            mode = sys.argv[i + 1]
    if sys.argv[1] == "--scheme":
        # argv2 may be a file path OR raw JSON (the picker passes the
        # cached scheme text) OR "-" for stdin
        arg = sys.argv[2]
        if arg == "-":
            doc = json.loads(sys.stdin.read())
        elif arg.startswith("{"):
            doc = json.loads(arg)
        else:
            doc = load_scheme(arg)
        print(json.dumps(dict(build_pairs(doc, mode))))
        return
    if sys.argv[1] == "--from-palette":
        colors = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
        pairs = pairs_from_palette(colors, mode)
        dst = Path(sys.argv[3])
        lines = [
            "# Generated by matugen-map.py (picker palette -> colors.toml).",
            "# Flat Selah theme keys; toml2colors.py derives colors.json from these.",
        ]
        lines += [f"{k} = {json.dumps(v)}" for k, v in pairs]
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])
    doc = load_scheme(src)

    def c(key):
        return dark(doc, key, mode)

    pairs = [
        ("mode", "light" if mode == "light" else "dark"),
        ("background", c("surface")),
        ("bg", c("surface")),
        ("dark_bg", c("surface_dim")),
        ("darker_bg", c("surface_container_lowest")),
        ("lighter_bg", c("surface_container_high")),
        ("selection", c("surface_container_highest")),
        ("selection_background", c("primary")),
        ("selection_foreground", c("on_primary")),
        ("foreground", c("on_background")),
        ("fg", c("on_background")),
        ("bright_fg", c("on_background")),
        ("light_fg", c("on_surface_variant")),
        ("dark_fg", c("outline")),
        ("muted", c("on_surface_variant")),
        ("accent", tonal(doc, 0.0, 0.62)),
        ("blue", tonal(doc, 0.0, 0.68)),
        ("bright_blue", tonal(doc, 0.0, 0.78)),
        ("cyan", c("tertiary")),
        ("bright_cyan", c("tertiary_fixed")),
        ("green", c("secondary")),
        ("bright_green", c("secondary_fixed")),
        ("magenta", tonal(doc, 0.08, 0.66)),
        ("bright_magenta", tonal(doc, 0.08, 0.76)),
        ("red", tonal(doc, -0.03, 0.62)),
        ("bright_red", tonal(doc, -0.03, 0.72)),
        ("orange", tonal(doc, -0.06, 0.66)),
        ("yellow", c("tertiary_fixed")),
        ("bright_yellow", c("tertiary_fixed")),
        ("brown", c("outline")),
        ("cursor", c("on_background")),
    ]
    # ANSI slots straight from the scheme's own base16 block.
    for i in range(16):
        pairs.append((f"color{i}", base16(doc, i, mode)))

    lines = [
        "# Generated by matugen-map.py (matugen scheme -> colors.toml).",
        "# Flat Selah theme keys; toml2colors.py derives colors.json from these.",
    ]
    for key, val in pairs:
        lines.append(f"{key} = {json.dumps(val)}")
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
