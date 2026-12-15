import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

// Lock-screen authentication — split out of LockScreen.qml.
//
// Two PAM stacks, two shell-local configs in assets/pam.d/: fingerprint
// FIRST, password as the fallback. They cannot share one stack —
// pam_fprintd's man page, LIMITATIONS, is explicit:
//
//   "The PAM stack is by design a serialised authentication, so it is
//    not possible for pam_fprintd to allow authentication through
//    passwords and fingerprints at the same time. It is up to the
//    application using the PAM services to implement separate PAM
//    processes and run separate authentication stacks separately. This
//    is the way multiple authentication methods are made available to
//    users of gdm for example."
//
// This file is that application.
//
// Order of operations when the lock engages (arm() from beginLock):
//
//   1. probe   is pam_fprintd.so installed AND does fprintd see a
//              device with a print enrolled? Re-probed on EVERY lock,
//              so installing fprintd or enrolling a finger needs no
//              shell restart.
//   2. print   one start() gives max-tries=3 scans (see
//              assets/pam.d/fprint); Success unlocks, anything else
//              falls through to the password.
//   3. pass    always available and NEVER gated on the probe — the
//              failsafe in LockScreen gates on the password config
//              alone, so a missing/broken fprintd can never leave the
//              session stranded behind a lock with no way through.
//
// Typing always wins: submit() aborts a running print attempt, so the
// user is never held hostage to the module's 30 s timeout.
//
// ⚠ quickshell hot-reloads QML on save: editing THIS file while locked
// destroys the auth objects mid-session. LockScreen's stranded-lock
// recovery re-engages on start — same as it always did.
Item {
    id: root

    visible: false

    // ——————— exposed state (LockScreen reads it, styles read it via lock) ———————

    // A lock session is live. Every handler re-checks this, which is
    // what makes abort()/completed callbacks that land AFTER an unlock
    // harmless instead of resurrecting failure state.
    property bool armed: false

    // The failsafe gate: beginLock() refuses to engage the session lock
    // while this is false. Driven by the FileView below, not by hand.
    property bool passwordConfigured: false

    // Password stack running. Drives the field's `enabled` flag and the
    // "Checking…" line — deliberately NOT "any auth running": folding
    // the print attempt in would disable the field while the reader
    // scans, and the user could no longer type to take over.
    property bool passwordActive: false
    property bool fingerprintActive: false

    property int failedAttempts: 0
    property string failureMessage: ""

    // Sticky faillock notice — "account is locked / N minutes left to
    // unlock". Kept separate from failureMessage so a lockout can never
    // be mistaken for yet another wrong password (the exact confusion
    // that made this shell's owner think their password had gone bad).
    property string lockMessage: ""

    property string pendingPassword: ""

    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
    readonly property string hint: fingerprintActive ? "Touch the fingerprint reader" : ""
    // what AuthStatus renders: the lockout notice wins over the generic
    // failure line while it is set
    readonly property string statusText: lockMessage.length > 0 ? lockMessage : failureMessage

    // probe results (internal)
    property bool fingerprintAvailable: false
    property bool fingerprintExhausted: false
    readonly property bool fingerprintReady: armed && fingerprintAvailable
                                             && !fingerprintExhausted && !passwordActive

    // LockScreen connects to these
    signal unlocked()
    signal refocus()

    // ——————— lifecycle ———————

    // Tear everything down. Does NOT touch passwordConfigured: that one
    // is owned by the FileView and must survive a lock/unlock cycle.
    function reset() {
        armed = false
        if (passwordPam.active) passwordPam.abort()
        if (fprintPam.active) fprintPam.abort()
        passwordActive = false
        fingerprintActive = false
        pendingPassword = ""
        failedAttempts = 0
        failureMessage = ""
        lockMessage = ""
        fingerprintAvailable = false
        fingerprintExhausted = false
        probe.running = false
    }

    // Called by beginLock() once the gate has been re-checked and the
    // compositor lock is engaged — never before, or a failed gate would
    // have already kicked off a fingerprint attempt on an unlocked
    // session.
    function arm() {
        reset()
        armed = true
        probe.running = true
    }

    // ——————— password stack ———————

    function submit(value) {
        const password = String(value || "")
        if (!armed || passwordActive || password.length === 0) return

        // Typing wins: drop a running print attempt so a stray touch on
        // the reader can't unlock under the user's fingers mid-type.
        if (fprintPam.active) fprintPam.abort()

        pendingPassword = password
        // Fresh attempt — if the account is still locked, preauth
        // re-issues the notice below; if it isn't, a stale one must not
        // shadow this attempt's real result.
        lockMessage = ""
        failureMessage = ""
        passwordActive = true

        if (!passwordPam.start()) {
            failAttempt()
            return
        }
        Qt.callLater(respond)
    }

    function respond() {
        if (!passwordActive || !passwordPam.active || !passwordPam.responseRequired) return
        passwordPam.respond(pendingPassword)
    }

    // Idempotent per attempt: `passwordActive` is the guard, so the
    // completed-after-error double delivery (and the deferred net in
    // onError) can only ever count once.
    function failAttempt() {
        if (!passwordActive) return
        passwordActive = false
        pendingPassword = ""
        failedAttempts += 1
        failureMessage = "Authentication failed (" + failedAttempts + ")"
        if (armed) refocus()
    }

    // Escape in the field dismisses the transient failure line. The
    // lockout notice is deliberately NOT cleared by this — pressing Esc
    // must not make a locked account look unlocked.
    function clearFailure() {
        failureMessage = ""
    }

    // ——————— faillock notices ———————
    // Exact wording comes from pam_faillock.so (strings read off the
    // installed module), so these prefixes are matched, not guessed.
    function noteLockMessage(text) {
        if (!text) return
        if (text.indexOf("The account is locked") === 0
            || text.indexOf("temporarily locked out") !== -1) {
            lockMessage = text
        } else if (text.indexOf("left to unlock)") !== -1) {
            // the countdown arrives as its own second message
            lockMessage = lockMessage.length > 0 ? lockMessage + "\n" + text : text
        }
    }

    // ——————— fingerprint stack ———————

    function startFingerprint() {
        if (!armed || fingerprintExhausted || !fingerprintAvailable || passwordActive) return
        if (!fprintPam.start()) {
            handOff()
            return
        }
        fingerprintActive = true
    }

    // User-invoked second chance: the print stack timed out or used
    // its 3 scans and handed off to the password — the lock field's
    // retry button clears the exhausted flag and starts a fresh stack.
    function retryFingerprint() {
        if (!armed || !fingerprintAvailable || passwordActive || fprintPam.active) return
        fingerprintExhausted = false
        startFingerprint()
    }

    // The print stack is over (failed / errored / timed out / user took
    // over) — the password field is next. Idempotent by design: PAM
    // emits error() and THEN completed(Error), so this is called twice.
    function handOff() {
        if (fingerprintExhausted) return
        fingerprintExhausted = true
        fingerprintActive = false
        if (armed && !passwordActive) refocus()
    }

    function log(event) {
        console.log("qs-lock " + new Date().toISOString() + " auth " + event)
    }

    // ——————— pieces ———————

    // The failsafe gate — beginLock() refuses to engage without this.
    // Shell-local on purpose: the config versions with the dotfiles and
    // needs no root to repair (qs-lock-pam).
    FileView {
        path: Quickshell.shellPath("assets/pam.d/passwd")
        watchChanges: true
        printErrors: false
        onLoaded: root.passwordConfigured = true
        onLoadFailed: root.passwordConfigured = false
        onFileChanged: reload()
    }

    // Availability probe, re-run on every lock. Exit 0 = the PAM module
    // is installed AND fprintd reports a device for this user with a
    // print enrolled. Both halves matter: the module alone would start
    // a stack that can only ever fail, and a device with nothing
    // enrolled would cost three scans before every password prompt.
    //
    // POSITIVE matching on `Fingerprints for user` — the string
    // fprintd-list prints only from the enrolled path (read off the
    // shipped binary, not the docs). Negative matching ("not the
    // no-enrolled message → available") would read `No devices available`
    // as success; requiring positive evidence fails SAFE instead: unsure
    // → no fingerprint → password prompt, which can never strand. The
    // two rejections below cover the case where fprintd-list prints its
    // header before the enrollment check.
    Process {
        id: probe
        command: ["sh", "-c",
            "test -e /usr/lib/security/pam_fprintd.so || exit 1\n" +
            "command -v fprintd-list >/dev/null 2>&1 || exit 1\n" +
            "out=$(timeout 5 fprintd-list \"$1\" 2>&1) || exit 1\n" +
            "printf '%s\\n' \"$out\" | grep -qF 'Fingerprints for user' || exit 1\n" +
            "printf '%s\\n' \"$out\" | grep -qi 'no fingers enrolled' && exit 1\n" +
            "printf '%s\\n' \"$out\" | grep -qi 'No devices available' && exit 1\n" +
            "exit 0",
            "fingerprint-probe", root.userName]

        onExited: (code) => {
            if (!root.armed) return
            root.fingerprintAvailable = code === 0
            if (code === 0) root.startFingerprint()
        }
    }

    PamContext {
        id: fprintPam
        config: "fprint"
        configDirectory: Quickshell.shellPath("assets/pam.d")
        user: root.userName

        // The print stack must never ask for a password — if a module
        // build ever does, take over rather than leave the conversation
        // hanging with nobody reading it.
        onPamMessage: {
            if (fprintPam.responseRequired) {
                fprintPam.abort()
                root.handOff()
            }
        }

        onCompleted: (result) => {
            root.fingerprintActive = false
            if (!root.armed) return
            if (result === PamResult.Success) {
                root.unlocked()
                return
            }
            // max-tries=3 inside assets/pam.d/fprint is what made this
            // a *third* failure rather than the first
            root.handOff()
        }

        onError: (error) => {
            if (!root.armed) return
            root.log("fprint-error: " + error)
            root.handOff()
        }
    }

    PamContext {
        id: passwordPam
        config: "passwd"
        configDirectory: Quickshell.shellPath("assets/pam.d")
        user: root.userName

        onResponseRequiredChanged: root.respond()

        onPamMessage: {
            root.noteLockMessage(passwordPam.message)
            root.respond()
        }

        onCompleted: (result) => {
            if (result === PamResult.Success) {
                root.passwordActive = false
                root.pendingPassword = ""
                if (root.armed) root.unlocked()
                return
            }
            if (!root.armed) {
                root.passwordActive = false
                root.pendingPassword = ""
                return
            }
            root.failAttempt()
        }

        onError: (error) => {
            root.log("pam-error: " + error)
            // completed(Error) is documented to follow this signal, and
            // failAttempt() is idempotent — so this deferred check is
            // purely the net for a build where it doesn't, and it can
            // never double-count.
            Qt.callLater(() => {
                if (root.armed && root.passwordActive) root.failAttempt()
            })
        }
    }
}
