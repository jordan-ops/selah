#!/usr/bin/env bash
# setup-fingerprint-pam — fingerprint auth for sudo, su, login and
# polkit (incl. the shell's polkit prompt) — but NOT at the SDDM
# greeter (cold-boot login stays password-only; fingerprint only
# unlocks an already-running session).
#
# Run ONCE with sudo (this process can't enter your password for you):
#   sudo ~/.config/quickshell/scripts/setup-fingerprint-pam.sh
# Undo with:
#   sudo ~/.config/quickshell/scripts/setup-fingerprint-pam.sh --remove
# Preview only:
#   sudo ~/.config/quickshell/scripts/setup-fingerprint-pam.sh --dry-run
#
# How it works: ONE insertion into /etc/pam.d/system-auth, directly
# after the faillock preauth line:
#   auth [success=1 default=ignore] pam_succeed_if.so service = sddm quiet
#   auth sufficient pam_fprintd.so max-tries=3 timeout=10
# ("sufficient" = a good finger skips the password entirely; a miss,
# timeout, or no reader falls through to pam_unix as before. Placed
# AFTER preauth so a faillock-locked account stays locked even with a
# matching finger.) sudo, su, login and polkit include system-auth.
# The gate: pam_succeed_if with `service = sddm` succeeds ONLY under
# the sddm service, and success=1 skips the next module
# (pam_fprintd) — so the greeter never prompts for a finger
# (cold boot = password only). Everywhere else the gate fails,
# default=ignore falls through, and pam_fprintd runs as before.
# IMPORTANT: the gate must precede pam_fprintd — if pam_fprintd ran
# first under sddm it would prompt, time out after 10s, and only
# then fall through to the password.
#
# polkit-1 had NO service file on this machine (polkitd was falling
# back to defaults) — this script creates the standard three-line
# include so the shell's polkit prompt goes through the same stack.
#
# Backups: <file>.bak-fprint-<timestamp> next to each edited file.
# --remove restores the newest backups and deletes a polkit-1 this
# script created.
set -euo pipefail

MODE=${1:-apply}
STAMP=$(date +%Y%m%d%H%M%S)
SYS_AUTH=/etc/pam.d/system-auth
POLKIT=/etc/pam.d/polkit-1
# Gate first, finger second: under sddm the gate succeeds and
# success=1 jumps OVER pam_fprintd (greeter = password only); for
# every other service it fails, default=ignore falls through to the
# finger prompt as before.
GATE_LINE='auth       [success=1 default=ignore]  pam_succeed_if.so   service = sddm quiet'
FPRINT_LINE='auth       sufficient            pam_fprintd.so   max-tries=3 timeout=10'

log() { printf '%s\n' "$*"; }

need_root() {
    if [ "$EUID" -ne 0 ]; then
        echo "setup-fingerprint-pam: run me with sudo:" >&2
        echo "  sudo $0 $MODE" >&2
        exit 1
    fi
}

backup() {
    local f=$1
    [ -f "$f" ] || return 0
    cp -a "$f" "$f.bak-fprint-$STAMP"
    log "backup: $f.bak-fprint-$STAMP"
}

apply() {
    # — system-auth: gate + fingerprint AFTER the faillock preauth line —
    if grep -q "pam_fprintd.so" "$SYS_AUTH"; then
        if grep -q "pam_succeed_if.so.*service = sddm" "$SYS_AUTH"; then
            log "system-auth: gated fingerprint already present — skipped"
        elif [ "$MODE" = "--dry-run" ]; then
            log "[dry-run] pam_fprintd present but ungated — would insert the sddm gate before it:"
            log "  $GATE_LINE"
        else
            backup "$SYS_AUTH"
            # Strip the old backwards gate (service != sddm) if present
            # — it skipped the finger everywhere EXCEPT sddm.
            awk -v gate="$GATE_LINE" '
                /pam_succeed_if\.so.*service != sddm/ { next }
                !done && /pam_fprintd\.so/ { print gate; done=1 }
                { print }
            ' "$SYS_AUTH" > "$SYS_AUTH.tmp"
            grep -q "pam_succeed_if.so.*service = sddm" "$SYS_AUTH.tmp" || { echo "gate insert failed — $SYS_AUTH untouched" >&2; rm -f "$SYS_AUTH.tmp"; exit 1; }
            cat "$SYS_AUTH.tmp" > "$SYS_AUTH"
            rm -f "$SYS_AUTH.tmp"
            log "system-auth: inserted sddm gate before pam_fprintd (password-only at SDDM)"
        fi
    else
        if [ "$MODE" = "--dry-run" ]; then
            log "[dry-run] would insert into $SYS_AUTH after the preauth line:"
            log "  $GATE_LINE"
            log "  $FPRINT_LINE"
        else
            backup "$SYS_AUTH"
            awk -v gate="$GATE_LINE" -v line="$FPRINT_LINE" '
                /^auth[[:space:]]+required[[:space:]]+pam_faillock\.so[[:space:]]+preauth/ && !done {
                    print; print gate; print line; done=1; next
                }
                { print }
            ' "$SYS_AUTH" > "$SYS_AUTH.tmp"
            grep -q "pam_fprintd.so" "$SYS_AUTH.tmp" || { echo "insert failed — $SYS_AUTH untouched" >&2; rm -f "$SYS_AUTH.tmp"; exit 1; }
            cat "$SYS_AUTH.tmp" > "$SYS_AUTH"
            rm -f "$SYS_AUTH.tmp"
            log "system-auth: inserted gated pam_fprintd after faillock preauth"
        fi
    fi

    # — polkit-1: create the standard include if missing —
    if [ ! -f "$POLKIT" ]; then
        if [ "$MODE" = "--dry-run" ]; then
            log "[dry-run] would create $POLKIT (auth/account/session include system-auth)"
        else
            cat > "$POLKIT" <<'EOF'
#%PAM-1.0
# Created by setup-fingerprint-pam.sh: polkit had no service file on
# this machine (polkitd was on defaults). Standard Arch include —
# fingerprint arrives via system-auth's pam_fprintd line.
auth     include  system-auth
account  include  system-auth
session  include  system-auth
EOF
            chmod 644 "$POLKIT"
            log "polkit-1: created (standard system-auth include)"
        fi
    else
        log "polkit-1: exists — left alone (system-auth covers it if it includes it)"
    fi
}

remove() {
    local restored=0 f bak
    for f in "$SYS_AUTH" "$POLKIT"; do
        bak=$(ls -t "$f".bak-fprint-* 2>/dev/null | head -n1 || true)
        if [ -n "$bak" ] && [ -f "$bak" ]; then
            cat "$bak" > "$f"
            log "restored $f from $bak"
            restored=1
        fi
    done
    if [ "$restored" = 0 ]; then
        # no backup taken by this script — strip our lines instead
        if grep -q "pam_fprintd.so" "$SYS_AUTH" 2>/dev/null; then
            sed -i '/pam_fprintd\.so/d; /pam_succeed_if\.so.*service = sddm/d; /pam_succeed_if\.so.*service != sddm/d' "$SYS_AUTH"
            log "system-auth: removed gated pam_fprintd lines (no backup found)"
        fi
    fi
    # polkit-1 was created by apply() if it has our marker comment
    if [ -f "$POLKIT" ] && grep -q "Created by setup-fingerprint-pam.sh" "$POLKIT" \
       && ! ls "$POLKIT".bak-fprint-* >/dev/null 2>&1; then
        rm -f "$POLKIT"
        log "polkit-1: removed (created by this script, no pre-existing backup)"
    fi
}

case "$MODE" in
    --remove) need_root; remove; log "done — fingerprint PAM removed" ;;
    --dry-run) apply; log "dry-run: nothing changed" ;;
    apply)
        need_root
        [ -e /usr/lib/security/pam_fprintd.so ] || { echo "pam_fprintd.so not found — install fprintd first" >&2; exit 1; }
        command -v fprintd-list >/dev/null || { echo "fprintd-list not found — install fprintd first" >&2; exit 1; }
        apply
        log ""
        log "done. Test it:  sudo true   (touch your finger when prompted)"
        log "SDDM stays password-only (the gate skips the finger there)."
        log "Undo anytime:   sudo $0 --remove"
        ;;
    *) echo "usage: $0 [--dry-run|--remove]" >&2; exit 1 ;;
esac
