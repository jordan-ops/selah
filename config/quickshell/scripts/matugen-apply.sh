#!/usr/bin/env bash
# matugen-apply.sh — wallpaper -> theme, via matugen (no aether binary).
#
# The drop-in replacement for aether-apply.sh's colour half:
#   matugen image <wp> --dry-run -j hex   -> full Material scheme JSON
#   matugen-map.py                        -> Selah colors.toml keys
#   switch-theme.sh                       -> the one trusted apply pipeline
# (--add-to, --wallhaven and --similar behave exactly as in
# aether-apply.sh; wallhaven.py resolves those before we get here.)
#
# Two ways in, both from the picker:
#   <wp> --scheme <file>   the exact matugen scheme the picker previewed
#                          (no adjustments / no preset in play)
#   <wp> --palette '<16>'  the picker's adjusted palette; the scheme is
#                          rebuilt from it by matugen-map.py --from-palette
# Without either, the scheme is extracted here.
#
# Usage: matugen-apply.sh <wallpaper> [options]
#   --mode <dark|light>        (default dark)
#   --scheme-type <type>       matugen scheme type (default tonal-spot)
#   --palette '<json>'         16 hex colours (picker-adjusted)
#   --scheme <file>            matugen scheme JSON (picker preview)
#   --add-to <theme>           just drop the file into a theme
#   --no-apply                 stage the theme, don't switch to it
#   --wallhaven <query...>     search wallhaven first (wallhaven.py)
#   --similar <id|url>         wallhaven "like this" search
#   --pick <first|random|N>    which wallhaven hit (default first)

set -u

usage() {
    echo "usage: matugen-apply.sh <wallpaper> [--mode dark|light] [--palette '<16>']" >&2
    echo "       matugen-apply.sh <wallpaper> --scheme <file> | --add-to <theme>" >&2
    echo "       matugen-apply.sh --wallhaven <query...> [--pick N] | --similar <id>" >&2
    exit 1
}

WP=""
MODE="dark"
SCHEME_TYPE="scheme-tonal-spot"
PALETTE=""
SCHEME_FILE=""
ADD_TO=""
NO_APPLY=0
WH_MODE=0
WH_SIMILAR=""
WH_QUERY=""
WH_ARGS=()
PICK="first"
WH_KEY=""

while [ $# -gt 0 ]; do
    case "$1" in
        --mode)        [ $# -ge 2 ] || usage; MODE="$2"; shift 2 ;;
        --scheme-type) [ $# -ge 2 ] || usage; SCHEME_TYPE="$2"; shift 2 ;;
        --palette)     [ $# -ge 2 ] || usage; PALETTE="$2"; shift 2 ;;
        --scheme)      [ $# -ge 2 ] || usage; SCHEME_FILE="$2"; shift 2 ;;
        --scheme-file) [ $# -ge 2 ] || usage; SCHEME_FILE="$2"; shift 2 ;;
        --add-to)      [ $# -ge 2 ] || usage; ADD_TO="$2"; shift 2 ;;
        --no-apply)    NO_APPLY=1; shift ;;
        --wallhaven)   WH_MODE=1; shift; WH_QUERY="$*" break ;;
        --similar)     WH_MODE=1; [ $# -ge 2 ] || usage; WH_SIMILAR="$2"; shift 2 ;;
        --pick)        [ $# -ge 2 ] || usage; PICK="$2"; shift 2 ;;
        --apikey)      [ $# -ge 2 ] || usage; WH_KEY="$2"; WH_ARGS+=(--apikey "$2"); shift 2 ;;
        --categories|--purity|--sorting|--order|--top-range|--at-least|--ratios|--seed|--page|--limit)
                       [ $# -ge 2 ] || usage; WH_ARGS+=("$1" "$2"); shift 2 ;;
        --light)       MODE="light"; shift ;;
        --*)           echo "matugen-apply: unknown option $1" >&2; usage ;;
        *)             [ -n "$WP" ] && usage; WP="$1"; shift ;;
    esac
done
[ "$WH_MODE" -eq 1 ] || [ -n "$WP" ] || usage
case "$MODE" in dark|light|smart) ;; *) echo "matugen-apply: --mode wants dark|light|smart" >&2; exit 1 ;; esac

HOME_DIR="$HOME"
THEMES_DIR="$HOME_DIR/.config/themes"
SWITCH="$HOME_DIR/.config/quickshell/scripts/switch-theme.sh"
MAP_PY="$HOME_DIR/.config/quickshell/scripts/matugen-map.py"
WH_PY="$HOME_DIR/.config/quickshell/scripts/wallhaven.py"
MARKER=".matugen-generated"
PY="python3"

command -v matugen >/dev/null 2>&1 || {
    echo "matugen-apply: 'matugen' is not on PATH (pacman -S matugen)" >&2; exit 1
}
command -v "$PY" >/dev/null 2>&1 || { echo "matugen-apply: python3 missing" >&2; exit 1; }

# --- resolve the wallpaper (wallhaven search first, if asked) -------------
if [ "$WH_MODE" -eq 1 ]; then
    [ -f "$WH_PY" ] || { echo "matugen-apply: missing $WH_PY" >&2; exit 1; }
    case "$PICK" in
        first|random) ;;
        ''|*[!0-9]*)
            echo "matugen-apply: --pick wants first, random or a number: $PICK" >&2
            exit 1 ;;
    esac
    if [ -n "$WH_SIMILAR" ]; then
        WH_CMD=(search --similar "$WH_SIMILAR")
        WH_DESC="for wallpapers like $WH_SIMILAR"
    elif [ -n "$WH_QUERY" ]; then
        WH_CMD=(search "$WH_QUERY")
        WH_DESC="for '$WH_QUERY'"
    else
        WH_CMD=(search --all)
        WH_DESC="for the latest wallpapers"
    fi
    if ! WH_RESULT="$("$PY" "$WH_PY" "${WH_CMD[@]}" --json "${WH_ARGS[@]}")"; then
        echo "matugen-apply: wallhaven search failed $WH_DESC" >&2
        exit 1
    fi
    COUNT="$(printf '%s' "$WH_RESULT" | "$PY" -c \
        'import json,sys; print(len(json.load(sys.stdin).get("results", [])))')"
    [ "$COUNT" -ge 1 ] || {
        echo "matugen-apply: wallhaven found nothing $WH_DESC" >&2; exit 1; }
    case "$PICK" in
        first)  IDX=1 ;;
        random) IDX=$(( (RANDOM % COUNT) + 1 )) ;;
        *)      IDX=$((10#$PICK)) ;;
    esac
    if [ "$IDX" -lt 1 ] || [ "$IDX" -gt "$COUNT" ]; then
        echo "matugen-apply: --pick $IDX outside the 1..$COUNT results" >&2
        exit 1
    fi
    IDX0=$((IDX - 1))
    WH_ID="$(printf '%s' "$WH_RESULT" | "$PY" -c \
        "import json,sys; print(json.load(sys.stdin)['results'][$IDX0]['id'])")"
    echo "matugen-apply: wallhaven pick $IDX/$COUNT -> $WH_ID"
    WH_DL=(download "$WH_ID")
    [ -n "$WH_KEY" ] && WH_DL+=(--apikey "$WH_KEY")
    if ! WP="$("$PY" "$WH_PY" "${WH_DL[@]}")"; then
        echo "matugen-apply: wallhaven download failed for $WH_ID" >&2
        exit 1
    fi
fi

[ -f "$WP" ] || { echo "matugen-apply: no such wallpaper: $WP" >&2; exit 1; }

case "$WP" in
    *.*) EXT="${WP##*.}" ;;
    *)   EXT="jpg" ;;
esac
EXT="$(printf '%s' "$EXT" | tr '[:upper:]' '[:lower:]')"

# --- add to an existing theme (unchanged behaviour) -------------------------
if [ -n "$ADD_TO" ]; then
    DEST_DIR="$THEMES_DIR/$ADD_TO"
    [ -d "$DEST_DIR" ] || { echo "matugen-apply: no such theme: $ADD_TO" >&2; exit 1; }
    BG="$DEST_DIR/backgrounds"
    [ -d "$BG" ] || BG="$DEST_DIR/wallpapers"
    mkdir -p "$BG"
    base="$(basename "$WP")"
    stem="${base%.*}"
    dest="$BG/$base"
    n=2
    while [ -e "$dest" ]; do
        if cmp -s "$WP" "$dest"; then
            echo "matugen-apply: '$ADD_TO' already has $base"
            exit 0
        fi
        dest="$BG/$stem-$n.$EXT"
        n=$((n + 1))
    done
    cp -f "$WP" "$dest"
    echo "matugen-apply: added $(basename "$dest") to '$ADD_TO'"
    exit 0
fi

[ -f "$SWITCH" ] || { echo "matugen-apply: missing $SWITCH" >&2; exit 1; }

# --- name the theme after the wallpaper -------------------------------------
base="$(basename "$WP")"
base="${base%.*}"
slug="$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]\{1,\}/-/g; s/^-*//; s/-*$//')"
[ -n "$slug" ] || slug="wallpaper"

same_as_wp() {   # did we already theme THIS file here?
    # markers are portable: "~/..." or a bare filename means $HOME-relative
    local recorded
    recorded="$(cat "$1/$MARKER" 2>/dev/null || true)"
    case "$recorded" in "~/"*) recorded="$HOME/${recorded#~/}" ;; "~") recorded="$HOME" ;; esac
    [ -n "$recorded" ] && [ "$recorded" = "$WP" ] && return 0
    # hand-renamed aether-era themes: honour the old marker too
    [ -f "$1/.aether-generated" ] && [ "$(cat "$1/.aether-generated")" = "$WP" ] && return 0
    for f in "$1"/backgrounds/default.* "$1"/wallpapers/default.*; do
        [ -f "$f" ] && cmp -s "$WP" "$f" && return 0
    done
    return 1
}

THEME_NAME="matugen-$slug"
n=2
while [ -d "$THEMES_DIR/$THEME_NAME" ]; do
    if same_as_wp "$THEMES_DIR/$THEME_NAME"; then break; fi
    THEME_NAME="matugen-$slug-$n"
    n=$((n + 1))
    [ "$n" -gt 200 ] && { echo "matugen-apply: cannot place '$slug'" >&2; exit 1; }
done
TARGET="$THEMES_DIR/$THEME_NAME"

# --- scheme -> colours.toml -------------------------------------------------
# --palette (picker-adjusted colours) wins over --scheme (happy path: the
# previewed scheme, untouched). Neither: extract here.
TMP="$(mktemp)"
SCHEME_TMP="$(mktemp)"
CT_TMP="$(mktemp)"
trap 'rm -f "$TMP" "$SCHEME_TMP" "$CT_TMP"' EXIT

if [ -n "$PALETTE" ]; then
    printf '%s' "$PALETTE" > "$SCHEME_TMP"
    "$PY" "$MAP_PY" --from-palette "$SCHEME_TMP" "$CT_TMP" ${MODE:+--mode "$MODE"} || {
        echo "matugen-apply: palette mapping failed" >&2; exit 1; }
elif [ -n "$SCHEME_FILE" ] && [ -f "$SCHEME_FILE" ]; then
    cp -f "$SCHEME_FILE" "$SCHEME_TMP"
    [ "$MODE" = "light" ] && LIGHT_ARG="--light" || LIGHT_ARG=""
    "$PY" "$MAP_PY" "$SCHEME_TMP" "$CT_TMP" $LIGHT_ARG || {
        echo "matugen-apply: scheme mapping failed" >&2; exit 1; }
else
    matugen image "$WP" -m "$MODE" -t "$SCHEME_TYPE" --dry-run -j hex \
        --prefer darkness > "$SCHEME_TMP" || {
        echo "matugen-apply: matugen extraction failed for $WP" >&2; exit 1; }
    [ "$MODE" = "light" ] && LIGHT_ARG="--light" || LIGHT_ARG=""
    "$PY" "$MAP_PY" "$SCHEME_TMP" "$CT_TMP" $LIGHT_ARG || {
        echo "matugen-apply: scheme mapping failed" >&2; exit 1; }
fi

grep -q '^background = ' "$CT_TMP" || {
    echo "matugen-apply: generated colours.toml has no background" >&2; exit 1; }

# --- stage the theme --------------------------------------------------------
cp -f "$WP" "$TMP"   # outside the destination: never delete our own source
mkdir -p "$TARGET/backgrounds"
case "$WP" in "$HOME"/*) printf '~%s' "${WP#$HOME}" > "$TARGET/$MARKER" ;; *) printf '%s' "$WP" > "$TARGET/$MARKER" ;; esac
rm -f "$TARGET/backgrounds"/default.*
cp -f "$TMP" "$TARGET/backgrounds/default.$EXT"
mv -f "$CT_TMP" "$TARGET/colors.toml"
trap 'rm -f "$TMP"' EXIT
rm -f "$TARGET/quickshell/colors.json"

echo "matugen-apply: created theme '$THEME_NAME'"

if [ "$NO_APPLY" -eq 1 ]; then
    mkdir -p "$TARGET/quickshell"
    "$PY" "$HOME_DIR/.config/quickshell/scripts/toml2colors.py" \
        "$TARGET/colors.toml" "$TARGET/quickshell/colors.json" || true
    echo "matugen-apply: not applying (--no-apply)"
    exit 0
fi
exec bash "$SWITCH" "$THEME_NAME"
