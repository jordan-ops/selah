#!/usr/bin/env bash
#
# install.sh — build this desktop from a clone of the repo.
#
#   ./install.sh              configs, wallpapers, fonts, active theme (no sudo)
#   ./install.sh --apps       ... plus every package, each installed --needed
#   ./install.sh --dry-run    print what would happen and change nothing
#   ./install.sh --skip-nvim  leave astro (lazy) plugin sync out of it
#   ./install.sh --help       show this help
#   ./install.sh --tui        text-based UI: select what to install
#
# HOW IT WORKS
#   Everything ends up as a symlink pointing back into this repo, so git is
#   the single source of truth: `git pull` updates the desktop, and an edit
#   made in ~/.config is an edit made here, ready to commit.
#
#       ln -s  ~/.dotfiles/config/quickshell  ~/.config/quickshell
#
#   A path that already exists is never overwritten in place — it is MOVED to
#   ~/.dotfiles-backups/<timestamp>/ first, so a re-run is always recoverable
#   and an old hand-made config is never thrown away.
#
#   Re-running is safe: correctly-linked paths are skipped, missing state files
#   are the only ones seeded, and your current font is left alone if you have
#   one already.
#
set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
BACKUP="$HOME/.dotfiles-backups/$(date +%Y%m%d-%H%M%S)"

DO_APPS=0
DO_LINKS=1
DO_NVM=1
DRY=0
LINKED=0
BACKED=0
TOUI=1  # default to TUI mode for first-time users

usage() {
    cat <<'EOF'
install.sh — build this desktop from a clone of the repo.

  ./install.sh              configs, wallpapers, fonts, active theme (no sudo)
  ./install.sh --apps       ... plus every package, each installed with --needed
  ./install.sh --dry-run    print what would happen and change nothing
  ./install.sh --skip-nvim  skip astro (lazy) plugin sync
  ./install.sh --help       show this help
  ./install.sh --tui        text-based UI: select what to install

Packages come from packages/official.txt (pacman), packages/aur.txt (yay) and
packages/fonts.txt (tried against the official repos first, yay second). Lines
starting with # and blank lines are ignored, so lists can carry notes.
The AUR step asks one question first: do you need NVIDIA drivers? The
default is no — right for VMs and machines without old NVIDIA hardware.

TUI lets you pick individual install stages (packages, configs, theme, etc.)
instead of running the full default flow.
EOF
    exit 0
}

# ————————————————————————————————————————————————————————
# Core helper functions
# ————————————————————————————————————————————————————————

head1() { printf '\n==> %s\n' "$*"; }
note()  { printf '    %s\n' "$*"; }
dry()   { printf '    DRY  %s\n' "$*"; }
run() {
    if [ "$DRY" = 1 ]; then dry "$*"; else "$@"; fi
}

# read_list <file> — package names with comments and blanks stripped.
read_list() {
    [ -f "$1" ] || return 0
    grep -hvE '^[[:space:]]*(#|$)' "$1" || true
}

# link_one <src> <dest> — dest becomes a symlink to src. Anything already at
# dest moves into the backup tree first (its path is preserved under
# ~/.dotfiles-backups/<stamp>/ so several runs never collide).
link_one() {
    local src="$1" dest="$2" rel
    if [ ! -e "$src" ]; then
        note "no source for $dest — skipped"
        return 0
    fi
    if [ -L "$dest" ] && [ "$(readlink -f -- "$dest")" = "$(readlink -f -- "$src")" ]; then
        return 0
    fi
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        rel="${dest#"$HOME"/}"
        if [ "$DRY" = 1 ]; then
            dry "backup $rel"
        else
            mkdir -p -- "$BACKUP/$(dirname -- "$rel")"
            mv -- "$dest" "$BACKUP/$rel"
            note "backed up $rel"
        fi
        BACKED=$((BACKED + 1))
    fi
    if [ "$DRY" = 1 ]; then
        dry "link   ${dest#"$HOME"/} -> ${src#"$HOME"/}"
    else
        mkdir -p -- "$(dirname -- "$dest")"
        ln -s -- "$src" "$dest"
    fi
    LINKED=$((LINKED + 1))
}

ask_yes() {
    local q="$1" reply=""
    if [ "$DRY" = 1 ]; then
        dry "ask: $q [y/N] -> no (dry-run default)"
        return 1
    fi
    printf '    %s [y/N] ' "$q"
    read -r reply || reply=""
    case "$reply" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

# ————————————————————————————————————————————————————————
# Install stages
# ————————————————————————————————————————————————————————

install_packages() {
    head1 "Packages (every one passed --needed)"
    local pkgs=() fonts=() off_fonts=() aur_fonts=() p

    if ! command -v sudo >/dev/null 2>&1; then
        note "no sudo on this system — skipping package installation"
        return 0
    fi

    mapfile -t pkgs < <(read_list "$REPO/packages/official.txt")
    local cpu_vendor=""
    cpu_vendor="$(grep -m1 '^vendor_id' /proc/cpuinfo 2>/dev/null | awk '{print $3}')"
    if [ "$cpu_vendor" = "GenuineIntel" ]; then
        pkgs+=(intel-ucode vulkan-intel)
        note "Intel CPU detected — adding intel-ucode + vulkan-intel"
    fi
    if [ -f /etc/default/grub ] || [ -d /boot/grub ]; then
        pkgs+=(grub)
        note "GRUB detected — adding grub"
    fi
    if ask_yes "install the linux-zen kernel (in addition to stock)?"; then
        pkgs+=(linux-zen linux-zen-headers)
    else
        note "stock kernel only — add later with: sudo pacman -S linux-zen linux-zen-headers"
    fi
    if [ "${#pkgs[@]}" -gt 0 ]; then
        note "pacman: ${#pkgs[@]} packages (official.txt + detected hardware)"
        run sudo pacman -S --needed "${pkgs[@]}"
    fi

    if ! command -v yay >/dev/null 2>&1; then
        note "yay missing — bootstrapping from the AUR"
        run sudo pacman -S --needed git base-devel
        if [ "$DRY" = 1 ]; then
            dry "build yay-bin from https://aur.archlinux.org/yay-bin"
        else
            local tmp
            tmp="$(mktemp -d)"
            git clone -q https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
            (cd "$tmp/yay-bin" && makepkg -si --noconfirm)
            rm -rf "$tmp"
        fi
    fi

    mapfile -t pkgs < <(read_list "$REPO/packages/aur.txt")
    if [ "${#pkgs[@]}" -gt 0 ] && command -v yay >/dev/null 2>&1; then
        local aur=() gpu=() gp p
        for p in "${pkgs[@]}"; do
            case "$p" in nvidia-*) gpu+=("$p") ;; *) aur+=("$p") ;; esac
        done
        if [ "${#gpu[@]}" -gt 0 ]; then
            local gpu_name=""
            gpu_name="$(lspci -nn 2>/dev/null | grep -iE 'vga|3d' | grep -i nvidia | head -1 | sed 's/.*: //')"
            case "$gpu_name" in
                "") note "no NVIDIA GPU detected — skipping ${gpu[*]}" ;;
                *)
                    if ask_yes "NVIDIA GPU found ($gpu_name) — install legacy ${gpu[*]}?"; then
                        aur+=("${gpu[@]}")
                    else
                        note "skipped — add later with: yay -S ${gpu[*]}"
                    fi
                    ;;
            esac
        fi
        local personal="aether affinity-appimage-bin appimagelauncher megasync-bin telegram-desktop-bin tensaku-bin tlauncher-installer"
        if ask_yes "install the author's personal apps (${personal})?"; then
            aur+=($personal)
        else
            note "personal apps skipped — add any later with: yay -S <name>"
        fi
        if [ "${#aur[@]}" -gt 0 ]; then
            note "yay: ${#aur[@]} packages (aur.txt${personal:+ + optional})"
            run yay -S --needed "${aur[@]}"
        fi
    fi

    mapfile -t fonts < <(read_list "$REPO/packages/fonts.txt")
    for p in "${fonts[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1; then off_fonts+=("$p"); else aur_fonts+=("$p"); fi
    done
    if [ "${#off_fonts[@]}" -gt 0 ]; then
        note "fonts from the official repos: ${#off_fonts[@]}"
        run sudo pacman -S --needed "${off_fonts[@]}"
    fi
    if [ "${#aur_fonts[@]}" -gt 0 ] && command -v yay >/dev/null 2>&1; then
        note "fonts from the AUR: ${#aur_fonts[@]}"
        run yay -S --needed "${aur_fonts[@]}"
    fi

    run mkdir -p "$HOME/.local/share/fonts"
    link_one "$REPO/config/quickshell/fonts/ArchivoBlack-Regular.ttf" \
        "$HOME/.local/share/fonts/ArchivoBlack-Regular.ttf"
    run fc-cache -f >/dev/null 2>&1 || true
}

enable_services() {
    head1 "Boot services (enabled for next login, nothing started now)"
    local svcs=() s
    if ! command -v systemctl >/dev/null 2>&1; then
        note "no systemctl — skipping"
        return 0
    fi
    if ! command -v sudo >/dev/null 2>&1; then
        note "no sudo — skipping"
        return 0
    fi
    mapfile -t svcs < <(read_list "$REPO/packages/services.txt")
    if [ "${#svcs[@]}" -eq 0 ]; then
        note "packages/services.txt is empty — nothing to enable"
        return 0
    fi
    for s in "${svcs[@]}"; do
        if [ "$DRY" = 1 ]; then
            dry "systemctl enable $s"
        elif sudo systemctl enable "$s" >/dev/null 2>&1; then
            note "enabled $s"
        else
            note "could not enable $s — run: sudo systemctl enable $s"
        fi
    done

    if [ "$DRY" = 1 ]; then
        dry "rfkill unblock wifi bluetooth"
    elif command -v rfkill >/dev/null 2>&1 && sudo rfkill unblock wifi bluetooth 2>/dev/null; then
        note "rfkill unblock wifi bluetooth"
    fi
}

link_configs() {
    head1 "Config symlinks"
    local d
    for d in "$REPO"/config/*; do
        [ -d "$d" ] || continue
        link_one "$d" "$HOME/.config/$(basename "$d")"
    done

    head1 "Personal scripts"
    for d in "$REPO"/local/bin/*; do
        [ -e "$d" ] || continue
        link_one "$d" "$HOME/.local/bin/$(basename "$d")"
    done
    note "~/.local/bin is deliberately not on PATH — binds call these by full path."

    for d in "$REPO"/local/share/*; do
        [ -e "$d" ] || continue
        link_one "$d" "$HOME/.local/share/$(basename "$d")"
    done

    if [ -f "$REPO/local/share/selah-video-dl/selah_video_downloader.json" ]; then
        run mkdir -p "$HOME/.config/chromium/NativeMessagingHosts"
        link_one "$REPO/local/share/selah-video-dl/selah_video_downloader.json" \
            "$HOME/.config/chromium/NativeMessagingHosts/selah_video_downloader.json"
    fi
    if [ -f "$REPO/local/share/selah-video-dl/chromium.desktop" ]; then
        run mkdir -p "$HOME/.local/share/applications"
        link_one "$REPO/local/share/selah-video-dl/chromium.desktop" \
            "$HOME/.local/share/applications/chromium.desktop"
    fi

    head1 "Home-path retargeting"
    local rel="" dest="" real=""
    for rel in \
        ".local/share/applications/chromium.desktop" \
        ".config/chromium/NativeMessagingHosts/selah_video_downloader.json" \
        ".config/qt5ct/qt5ct.conf" \
        ".config/hypr/hyprlock.conf"; do
        dest="$HOME/$rel"
        [ -e "$dest" ] || continue
        if [ -L "$dest" ]; then
            real="$(readlink -f -- "$dest")"
        fi
        if [ "$DRY" = 1 ]; then
            dry "retarget $rel (copy + home rewrite) -> $HOME"
            continue
        fi
        if [ -n "$real" ]; then
            rm -f -- "$dest"
            cp -a -- "$real" "$dest"
        fi
        sed -E -i \
            -e "s|/home/[^/]+/|$HOME/|g" \
            -e "s|%h/|$HOME/|g" \
            "$dest"
        note "retargeted $rel -> $HOME"
    done

    head1 "Wallpapers"
    run mkdir -p "$HOME/Wallpapers"
    for d in "$REPO"/wallpapers/*; do
        [ -e "$d" ] || continue
        link_one "$d" "$HOME/Wallpapers/$(basename "$d")"
    done
    if [ -f "$REPO/config/quickshell/scripts/seed-wallpapers.sh" ]; then
        run bash "$REPO/config/quickshell/scripts/seed-wallpapers.sh" || true
    fi
}

seed_state() {
    head1 "State seeds (only files that don't exist yet)"
    local f dest old
    run mkdir -p "$HOME/.local/state/quickshell"
    for f in "$REPO"/state/quickshell/*; do
        [ -e "$f" ] || continue
        dest="$HOME/.local/state/quickshell/$(basename "$f")"
        if [ -e "$dest" ]; then
            note "kept $(basename "$f") (already set on this machine)"
            continue
        fi
        if [ "$DRY" = 1 ]; then
            dry "seed   state/quickshell/$(basename "$f")"
        else
            cp -a -- "$f" "$dest"
            old=$(cat "$f")
            sed -E -i "s|/home/[^/]+/|$HOME/|g" "$dest"
            note "seeded $(basename "$f")"
            [ "$old" = "$(cat "$dest")" ] || note "retargeted $(basename "$f") -> $HOME"
        fi
    done
}

restore_appearance() {
    head1 "Appearance"
    local scripts="$REPO/config/quickshell/scripts"
    local fam size

    if [ -e "$HOME/.config/fontconfig/fonts.conf" ]; then
        note "fonts.conf present — leaving your current font alone"
    else
        fam="$(cat "$REPO/state/quickshell/current-font" 2>/dev/null || true)"
        if [ -z "$fam" ]; then
            note "no current-font recorded — skipping"
        elif fc-list 2>/dev/null | grep -Fqi -- "$fam"; then
            run bash "$scripts/set-font.sh" "$fam" || note "set-font.sh failed"
        else
            note "font '$fam' not installed yet — run with --apps, then re-run"
        fi
    fi

    if [ ! -e "$HOME/.local/state/quickshell/text-size" ] && [ -f "$scripts/set-text-size.sh" ]; then
        size="$(cat "$REPO/state/quickshell/text-size" 2>/dev/null || true)"
        [ -n "$size" ] && run bash "$scripts/set-text-size.sh" "$size" || true
    fi
}

apply_theme() {
    head1 "Active theme"
    local theme sh
    theme="$(cat "$REPO/state/quickshell/current-theme" 2>/dev/null || true)"
    if [ -z "$theme" ]; then
        note "no active theme recorded — skipping"
        return 0
    fi
    if [ ! -d "$HOME/.config/themes/$theme" ]; then
        note "theme '$theme' not present — skipping"
        return 0
    fi
    sh="$REPO/config/quickshell/scripts/switch-theme.sh"
    note "$theme — regenerates hypr/kitty/GTK/shell colours + wallpaper"
    run bash "$sh" "$theme" || note "switch-theme.sh failed (continuing)"
}

install_greeter() {
    [ "$DO_APPS" = 1 ] || return 0
    local sh="$REPO/config/quickshell/scripts/selah-sddm.sh"
    [ -f "$sh" ] || return 0
    [ -d "$HOME/.local/share/sddm/themes/selah" ] || return 0
    command -v sudo >/dev/null 2>&1 || return 0
    head1 "SDDM greeter"
    if [ "$DRY" = 1 ]; then
        dry "sudo bash selah-sddm.sh set selah   (root copy + /etc/sddm.conf.d/selah.conf)"
    elif sudo bash "$sh" set selah >/dev/null 2>&1; then
        note "installed and set to 'selah' (live at next boot)"
    else
        note "could not install — run when you have sudo:"
        note "  sudo bash ${sh/#$HOME/~} set selah"
    fi
}

check_quickshell() {
    command -v qs >/dev/null 2>&1 && return 0
    note "quickshell missing — the bar will NOT start!"
    note "  sudo pacman -S quickshell   (it is listed in packages/official.txt)"
    return 0
}

seed_default_apps() {
    head1 "Default apps"
    local sh="$REPO/config/quickshell/scripts/default-apps.sh"
    if [ ! -f "$sh" ]; then
        note "default-apps.sh missing — skipped"
        return 0
    fi
    if ! command -v xdg-mime >/dev/null 2>&1; then
        note "xdg-mime not found (xdg-utils) — skipped"
        return 0
    fi
    run bash "$sh" seed || note "default-apps seed failed (continuing)"
}

sync_nvim() {
    [ "$DO_NVM" = 1 ] || return 0
    command -v nvim >/dev/null 2>&1 || return 0
    if pgrep -x nvim >/dev/null 2>&1; then
        note "nvim is running — skip plugin sync (re-run later)"
        return 0
    fi
    head1 "AstroVim plugins"
    run timeout 900 nvim --headless "+Lazy! sync" +qa >/dev/null 2>&1 \
        || note "plugin sync failed — open nvim once and run :Lazy sync"
}

# ————————————————————————————————————————————————————————
# TUI mode — text-based UI using read-based menu
# ————————————————————————————————————————————————————————

tui_select() {
    # bash read-based multi-select menu
    # args: title description option1 option2 ...
    local title="$1" description="$2"
    shift 2
    local options=("$@")
    local selected=()
    local i num ans ans_idx

    while true; do
        clear 2>/dev/null || true
        echo "=== $title ==="
        echo "$description"
        echo
        for i in "${!options[@]}"; do
            if [[ " ${selected[*]} " =~ " $((i+1)) " ]]; then
                echo " * $((i+1))) ${options[$i]}"
            else
                echo "   $((i+1))) ${options[$i]}"
            fi
        done
        echo
        printf '  selected: '
        for s in "${selected[@]+"${selected[@]}"}"; do
            printf '%d ' "$s"
        done
        printf '\n'
        echo "  [space N] toggle  [enter] done  [q] quit"
        read -p "Enter choices: " ans

        # handle quit
        if [[ "$ans" =~ ^[Qq]$ ]]; then
            echo "0"
            return 0
        fi

        # handle done (empty input)
        if [[ -z "$ans" ]]; then
            # output selected indices
            for s in "${selected[@]}"; do
                printf '%d ' "$s"
            done
            printf '\n'
            return 0
        fi

        # parse space-separated numbers
        for num in $ans; do
            if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "${#options[@]}" ]; then
                idx=$num
                # toggle selection
                if [[ " ${selected[*]} " =~ " $idx " ]]; then
                    # remove: remove all occurrences
                    selected=("${selected[@]/$idx}")
                else
                    # add
                    selected+=("$idx")
                fi
            fi
        done

        # sort selected numerically
        if [ "${#selected[@]}" -gt 0 ]; then
            IFS=$'\n' selected=($(printf '%s\n' "${selected[@]}" | sort -n)) || true
            unset IFS
        fi
    done
}

# tui_mode — present a menu of install stages and let the user choose
tui_mode() {
    head1 "Selah desktop installer — TUI mode"
    note "Select the components you want installed."
    note "Press [space] N to toggle, [enter] to confirm, [q] to quit without installing."
    echo

    local tui_options=(
        "1) Packages (official + AUR, hardware-detected: Intel microcode/Vulkan, GRUB when present, Zen kernel on request, NVIDIA only when detected + confirmed)"
        "2) Config symlinks (hypr, qml, systemd units, home-path retargeting)"
        "3) State seeds (wallpaper, theme, font records)"
        "4) Appearance (fontconfig + gsettings + kitty)"
        "5) Active theme application"
        "6) SDDM greeter installation"
        "7) AstroVim plugin sync"
        "8) Enable boot services (sddm, NetworkManager, bluetooth)"
        "9) Default apps seeding"
        "10) All of the above (default flow)"
    )

    # show TUI and get selections
    local selected_indices
    selected_indices=$(tui_select "Selah Install TUI" \
        "Use [space] N to toggle, [enter] to confirm your choices, [q] to quit:" \
        "${tui_options[@]}")

    # handle quit
    if [ "$selected_indices" = "0" ] || [ -z "$selected_indices" ]; then
        note "TUI cancelled — no changes made."
        exit 0
    fi

    # parse selected indices and map to DO_* flags
    local do_pkgs=0 do_links=0 do_appearance=0 do_theme=0 do_greeter=0 do_nvim=0 do_services=0 do_apps=0

    for idx in $selected_indices; do
        case "$idx" in
            1) do_pkgs=1 ;;
            2) do_links=1 ;;
            3) note "  (state seeds included with config symlinks)" ;;
            4) do_appearance=1 ;;
            5) do_theme=1 ;;
            6) do_greeter=1 ;;
            7) do_nvim=1 ;;
            8) do_services=1 ;;
            9) do_apps=1 ;;
            10) do_pkgs=1; do_links=1; do_appearance=1; do_theme=1; do_greeter=1; do_nvim=1; do_services=1; do_apps=1 ;;
        esac
    done

    # Run the selected stages
    head1 "dotfiles install"
    note "repo   ${REPO/#$HOME/~}"
    note "backup ${BACKUP/#$HOME/~}"
    [ "$DRY" = 1 ] && note "DRY RUN — nothing will be changed"

    [ "$DO_APPS" = 1 ] || [ $do_apps -eq 1 ] && { install_packages; enable_services; check_quickshell; }
    [ "$DO_LINKS" = 1 ] || [ $do_links -eq 1 ] && { link_configs; seed_state; }
    [ "$DO_APPS" = 1 ] || [ $do_appearance -eq 1 ] && restore_appearance
    [ "$DO_APPS" = 1 ] || [ $do_theme -eq 1 ] && apply_theme
    [ "$DO_APPS" = 1 ] || [ $do_greeter -eq 1 ] && install_greeter
    [ "$DO_NVM" = 1 ] || [ $do_nvim -eq 1 ] && sync_nvim

    if [ "$DO_APPS" = 1 ] || [ $do_services -eq 1 ]; then
        enable_services
    fi

    head1 "Done"
    note "linked $LINKED path(s), backed up $BACKED to ${BACKUP/#$HOME/~}"
    [ "$DRY" = 1 ] && note "dry run: re-run without --dry-run to apply"
    command -v hyprctl >/dev/null 2>&1 && run hyprctl reload || true
    note "bar not running? it starts with the session (autostart.lua runs \`qs\")"
}

# ————————————————————————————————————————————————————————
# Parse arguments
# ————————————————————————————————————————————————————————

# Check if any "non-tui" flags are present — if so, skip TUI default.
# The only flag that should still trigger the normal flow is --tui itself
# (redundant default) plus any other install flag.
tui_skip=0
for arg in "$@"; do
    case "$arg" in
        --apps|--links|--no-links|--dry-run|--skip-nvim|-h|--help)
            tui_skip=1
            ;;
    esac
done

# Only override TOUI=1 default if the user passed a non-tui flag.
# If they just ran ./install.sh with no args, TOUI stays 1.
if [ "$tui_skip" = 1 ]; then
    TOUI=0
fi

for arg in "$@"; do
    case "$arg" in
        --apps)     DO_APPS=1 ;;
        --links)    DO_LINKS=1 ;;
        --no-links) DO_LINKS=0 ;;
        --dry-run)  DRY=1 ;;
        --skip-nvim) DO_NVM=0 ;;
        -h|--help)  usage ;;
        --tui)      TOUI=1 ;;
        *) printf 'unknown option: %s (try --help)\n' "$arg" >&2; exit 2 ;;
    esac
done

# ------- TUI mode -------
if [ "$TOUI" = 1 ]; then
    tui_mode
    exit 0
fi

# ------- default flow -------

head1 "dotfiles install"
note "repo   ${REPO/#$HOME/~}"
note "backup ${BACKUP/#$HOME/~}"
[ "$DRY" = 1 ] && note "DRY RUN — nothing will be changed"

[ "$DO_APPS" = 1 ] && { install_packages; enable_services; check_quickshell; }
[ "$DO_LINKS" = 1 ] && { link_configs; seed_state; }
seed_default_apps
[ "$DO_APPS" = 1 ] && restore_appearance
[ "$DO_APPS" = 1 ] && apply_theme
[ "$DO_APPS" = 1 ] && install_greeter
[ "$DO_NVM" = 1 ] && sync_nvim

head1 "Done"
note "linked $LINKED path(s), backed up $BACKED to ${BACKUP/#$HOME/~}"
[ "$DRY" = 1 ] && note "dry run: re-run without --dry-run to apply"
command -v hyprctl >/dev/null 2>&1 && run hyprctl reload || true
note "bar not running? it starts with the session (autostart.lua runs \`qs\")"