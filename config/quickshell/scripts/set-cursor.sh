#!/usr/bin/env bash
# set-cursor — apply a cursor theme live and persist it.
#   usage: set-cursor.sh <theme-dir-name> [size]
#
# Live:    hyprctl setcursor (Hyprland native cursor + XWayland env)
#          plus hl.config cursor theme/size eval as belt-and-braces.
# Persist: the managed block between selah-cursor markers in
#          ~/.config/hypr/env.lua (XCURSOR_THEME / HYPRCURSOR_THEME /
#          sizes — applied by Hyprland at next login for every app it
#          spawns), an ~/.icons/default fallback theme, gsettings for
#          GTK, and the shell's settings.json cursor.theme key so the
#          Settings dropdown reopens on the right entry.
set -euo pipefail

THEME=${1:?usage: set-cursor.sh <theme> [size]}
SIZE=${2:-20}

# theme names are directory names — anything else is a typo or an
# injection attempt; the lua eval below interpolates the name.
if ! [[ $THEME =~ ^[A-Za-z0-9_.-]+$ ]]; then
    echo "set-cursor: invalid theme name: $THEME" >&2; exit 1
fi
if ! [[ $SIZE =~ ^[0-9]+$ ]]; then
    echo "set-cursor: invalid size: $SIZE" >&2; exit 1
fi

# must resolve to a real theme dir (hyprcursor manifest or XCursor set)
FOUND=""
for base in "$HOME/.local/share/icons" "$HOME/.icons" "/usr/share/icons"; do
    d="$base/$THEME"
    if [ -e "$d/manifest.hl" ] || [ -e "$d/manifest.hlcursor" ] \
       || [ -d "$d/cursors" ] || [ -d "$d/hyprcursors" ]; then
        FOUND=$d; break
    fi
done
[ -n "$FOUND" ] || { echo "set-cursor: no such cursor theme: $THEME" >&2; exit 1; }

# — live apply —
hyprctl setcursor "$THEME" "$SIZE" >/dev/null 2>&1 || true
hyprctl eval "hl.config({cursor={theme=\"$THEME\", size=$SIZE}})" >/dev/null 2>&1 || true

# — persist into env.lua's managed block (first-touch .bak) —
ENV_LUA="$HOME/.config/hypr/env.lua"
if [ -f "$ENV_LUA" ]; then
    THEME="$THEME" SIZE="$SIZE" ENV_LUA="$ENV_LUA" python3 - <<'PY'
import os, re, sys
path = os.environ["ENV_LUA"]
src = open(path).read()
if not os.path.exists(path + ".bak"):
    open(path + ".bak", "w").write(src)
theme, size = os.environ["THEME"], os.environ["SIZE"]
block = (
    "-- selah-cursor:start (managed by scripts/set-cursor.sh — do not edit between markers)\n"
    f'hl.env("XCURSOR_THEME", "{theme}")\n'
    f'hl.env("HYPRCURSOR_THEME", "{theme}")\n'
    f'hl.env("XCURSOR_SIZE", "{size}")\n'
    f'hl.env("HYPRCURSOR_SIZE", "{size}")\n'
    "-- selah-cursor:end\n"
)
# drop any pre-existing standalone size/theme env lines so the block is
# the only source (they were hand-written before this script existed)
src = re.sub(r'^hl\.env\("(XCURSOR|HYPRCURSOR)_(THEME|SIZE)".*\n', "", src, flags=re.M)
if "-- selah-cursor:start" in src:
    src = re.sub(r"-- selah-cursor:start.*?-- selah-cursor:end\n", block, src, flags=re.S)
else:
    src = src.rstrip() + "\n\n" + block
open(path, "w").write(src)
PY
fi

# — XCursor fallback theme for apps that never got the env —
mkdir -p "$HOME/.icons/default"
printf '[Icon Theme]\nName=Default\nInherits=%s\n' "$THEME" > "$HOME/.icons/default/index.theme"

# — GTK cursor theme (best effort; switch-theme.sh owns the rest) —
command -v gsettings >/dev/null 2>&1 && \
    gsettings set org.gnome.desktop.interface cursor-theme "$THEME" 2>/dev/null || true

# — shell settings mirror (the dropdown's reopen state) —
qs ipc call settings set cursor.theme "$THEME" >/dev/null 2>&1 || true
qs ipc call settings set cursor.size "$SIZE" >/dev/null 2>&1 || true

echo "cursor: $THEME ($SIZE) applied"
