#!/usr/bin/env bash
# cursor-resume — put the pointer back after the machine wakes up.
#
# Hyprland 0.57.2 loses the cursor across a suspend: once the machine
# wakes (and the session-lock screen is dismissed) the pointer is
# invisible until the config is re-applied — `hyprctl reload` by hand is
# the workaround. This watcher listens for logind's PrepareForSleep
# signal and catches the resume edge (the `false` argument) no matter
# what put the machine to sleep — quickshell's idle chain, the power
# menu, the lid switch, a systemd timer — then runs that workaround
# itself.
#
# It runs two passes per wake: one as the display pipeline comes back,
# and a second ~15 s later, around the moment an unlock lands (dropping
# the ext-session-lock surface is the other moment the cursor can go
# missing).
#
#   cursor-resume.sh            watch — what the systemd unit runs
#   cursor-resume.sh --restore  run one restore pass right now
#   cursor-resume.sh --test     dry run: prove hyprctl is reachable and
#                               print the theme/size that would be used
set -u

readonly THEME_FALLBACK="Bibata-Modern-Classic"
readonly SIZE_FALLBACK=20

log() { printf 'cursor-resume: %s\n' "$*"; }

# hyprctl talks to $XDG_RUNTIME_DIR/hypr/$HIS/.socket.sock. The user
# manager normally carries HYPRLAND_INSTANCE_SIGNATURE already; if it
# doesn't (manager restarted, odd login path) fall back to the newest
# instance dir on disk so the first wake after that still works.
ensure_hyprland() {
	local root="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
	if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] &&
	   [ -S "$root/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock" ]; then
		return 0
	fi
	local dir
	dir=$(find "$root" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' 2>/dev/null |
		sort -rn | head -n 1 | cut -d' ' -f2-)
	[ -n "$dir" ] || return 1
	HYPRLAND_INSTANCE_SIGNATURE=${dir##*/}
	export HYPRLAND_INSTANCE_SIGNATURE
	return 0
}

# Theme and size follow whatever the session is wearing: env.lua's
# managed block is what set-cursor.sh writes, so a theme switched later
# through the Settings dropdown is picked up here without edits.
cursor_theme() {
	if [ -n "${HYPRCURSOR_THEME:-}" ]; then printf '%s' "$HYPRCURSOR_THEME"; return; fi
	local hit
	hit=$(grep -o 'hl\.env("HYPRCURSOR_THEME", "[^"]*"' "$HOME/.config/hypr/env.lua" 2>/dev/null |
		sed 's/.*", "//; s/"$//')
	printf '%s' "${hit:-$THEME_FALLBACK}"
}

cursor_size() {
	if [ -n "${HYPRCURSOR_SIZE:-}" ]; then printf '%s' "$HYPRCURSOR_SIZE"; return; fi
	local hit
	hit=$(grep -o 'hl\.env("HYPRCURSOR_SIZE", "[^"]*"' "$HOME/.config/hypr/env.lua" 2>/dev/null |
		sed 's/.*", "//; s/"$//')
	printf '%s' "${hit:-$SIZE_FALLBACK}"
}

# One restore pass: re-set the theme (cheap, rebuilds the sprites) and
# then reload — reload is the part proven to bring the pointer back, so
# it runs last and leaves the session in the known-good state.
restore_cursor() {
	ensure_hyprland || { log "no live Hyprland instance to talk to"; return 1; }
	local theme size attempt
	theme=$(cursor_theme)
	size=$(cursor_size)
	# DRM and libinput are still settling at the resume edge.
	sleep 2
	for attempt in 1 2 3; do
		hyprctl setcursor "$theme" "$size" >/dev/null 2>&1 || true
		if hyprctl reload >/dev/null 2>&1; then
			log "cursor restored ($theme $size, attempt $attempt)"
			return 0
		fi
		sleep 2
	done
	log "hyprctl reload failed 3x — cursor NOT restored"
	return 1
}

case "${1:-}" in
	--test)
		if ensure_hyprland; then
			printf 'hyprland instance: %s\n' "$HYPRLAND_INSTANCE_SIGNATURE"
			printf 'hyprctl:           %s\n' "$(hyprctl version 2>/dev/null | head -n 1)"
			printf 'would set cursor:  %s %s\n' "$(cursor_theme)" "$(cursor_size)"
		else
			echo "no live Hyprland instance found" >&2
			exit 1
		fi
		exit 0
		;;
	--restore)
		restore_cursor
		exit $?
		;;
	"")
		;;
	*)
		echo "usage: cursor-resume.sh [--test|--restore]" >&2
		exit 2
		;;
esac

log "watching logind for resume"
# The match keeps only PrepareForSleep, so any `boolean false` line is
# the resume edge. dbus-monitor falls back to eavesdropping when
# BecomeMonitor is refused — broadcast signals still arrive either way.
dbus-monitor --system \
	"type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'" |
while IFS= read -r line; do
	case "$line" in
		*"boolean true"*)
			log "suspend requested"
			;;
		*"boolean false"*)
			log "resumed"
			restore_cursor &
			# Second pass: by now an unlock has usually happened, which
			# is the other point the cursor can be lost.
			(sleep 13; restore_cursor) &
			;;
	esac
done

# dbus-monitor gone (bus restart) — exit so systemd brings a fresh one up.
log "dbus-monitor exited"
exit 1
