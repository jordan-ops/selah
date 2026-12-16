import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "./lock" as Lock
import "./services" as Services

// quickshell-native lock screen — replaces hyprlock entirely.
//
// Uses the real ext-session-lock protocol: WlSessionLock creates one
// WlSessionLockSurface per screen and the compositor itself guarantees
// nothing renders above it and input goes nowhere else — a genuine lock,
// not a fullscreen overlay. Auth moved out to LockAuth.qml: fingerprint
// first (assets/pam.d/fprint — 3 scans), password fallback
// (assets/pam.d/passwd). Both are shell-local, so nothing under
// /etc/pam.d is involved and the configs version with the dotfiles;
// `qs-lock-pam` verifies/repairs them by hand.
//
// Adapted from omarchy's shell/plugins/lock (Service.qml).
//
// The layout is NOT in here: lock/ holds five styles (Classic, Card,
// Minimal, Magazine, Clock), lock.style in settings.json picks one and the
// Loader below draws it. This file owns the session lock and the auth
// state every style reads — see lock/Classic.qml for the shape of
// the contract: property lock + function focusField().
//
// FAILSAFE: never engages the lock unless assets/pam.d/passwd is known
// to exist — locking into a state that can't authenticate would strand
// the session (TTY recovery only). Missing file → hyprctl notify
// instead. The gate itself is LockAuth.passwordConfigured, driven by
// the FileView in that file.
//
// ⚠ quickshell hot-reloads QML on save: editing files while locked
// destroys the lock client mid-session. hyprland keeps the lock when the
// client dies, so the stranded-lock check below re-engages it on start.
Item {
    id: root

    // non-visual host: 0×0. The visible parts are the lock surfaces
    // created per-screen by WlSessionLock below.
    visible: false

    // sessionLock is lockLoader.item (see the Loader below) — recreated
    // per lock cycle, hence the null guards everywhere it's read
    readonly property var sessionLock: lockLoader.item
    readonly property bool locked: lockRequested
        || (sessionLock && sessionLock.locked)
        || (sessionLock && sessionLock.secure)
    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")

    property bool lockRequested: false
    // One stranded-lock recovery (clear_crashed_lockscreen → beginLock)
    // per lock cycle. Cleared on a real lock or a real unlock, so a lock
    // that keeps failing can't spin the clear → beginLock → fail → clear
    // loop forever; the give-up path logs instead.
    property bool lockRecoveryUsed: false
    // Set at the start of this tree's teardown (reload/quit) so the
    // lock-state handlers never write into a dying object graph.
    property bool lockTearingDown: false
    // One automatic quickshell-restart repair per process (see
    // lockWatchProbe's persistent-failure branch) — never a loop.
    property bool lockAutoRepairUsed: false

    // quickshell destroys this whole tree on every config reload —
    // including while the session is locked. Destroying WlSessionLock
    // while locked leaves its PROCESS-GLOBAL manager holding the lock
    // forever: every later lock fails "Failed to acquire session lock"
    // until qs restarts, and the compositor stays locked with no UI —
    // the exact stranded session this file exists to prevent (seen
    // 01:05:18: reload during a lock → recovery ran → acquire failed).
    // Unlock HERE, before any child is destroyed, so
    // ext_session_lock_v1.unlock_and_destroy goes out with every object
    // intact (~WlSessionLock's own error text sanctions
    // Component.onDestruction for exactly this). Trade-off: a reload or
    // clean quit while locked fails OPEN. A real crash never runs QML
    // destructors, so crash-while-locked still fails CLOSED and the
    // startup stranded-lock check recovers it in a fresh process.
    Component.onDestruction: {
        lockTearingDown = true
        if (sessionLock && sessionLock.locked) sessionLock.locked = false
    }

    // ——————— auth state, read straight out of LockAuth ———————
    // The styles (lock/*.qml) and the settings preview keep the exact
    // contract they had when this state lived inline here, so nothing in
    // lock/ changed how it reads — only where the values come from.
    readonly property bool passwordPamConfigured: auth.passwordConfigured
    readonly property bool authenticatingPassword: auth.passwordActive
    readonly property bool fingerprintActive: auth.fingerprintActive
    readonly property bool fingerprintAvailable: auth.fingerprintAvailable
    readonly property bool fingerprintExhausted: auth.fingerprintExhausted
    readonly property string authHint: auth.hint
    readonly property string failureMessage: auth.statusText
    readonly property int failedAttempts: auth.failedAttempts

    // ——————— idle chain (shell.json "idle": { lock, sleep }) ———————
    // Stage two of three: screensaver (services/Screensaver.qml) →
    // lock (below) → suspend. The settings app's chips write the keys
    // through scripts/set-idle.sh; the watch below re-arms the monitors
    // live. Every stage has its own timeout and skips independently —
    // screensaver off just drops its step, lock still fires at
    // "Lock after" (stage three re-checks the lock itself, so the order
    // holds even if the chips are configured out of order). All stages
    // stay quiet while KeepAwake asked the session to stay up (same
    // belt order everywhere), and the same beginLock() path Super+L
    // takes — never while the session is already locked.
    property int idleLockSeconds: 300
    // Stage three, the suspend step: 0 = the "Never" chip, which stops
    // the monitor and the watchdog below entirely.
    property int idleSleepSeconds: 1800
    // wall ms until a refused `systemctl suspend` may be retried
    property double sleepBackoffUntil: 0
    // awakeClock reading of the last observed input (0 = shell start —
    // the clock starts there too)
    property double lastActivityMs: 0
    // armed = the monitors exist and count. Flipping this false→true is
    // how rearmIdle() re-creates them; it is a separate property because
    // assigning to `enabled` directly would shatter the bindings the
    // monitors declare on it. The flip must be SPLIT across two
    // event-loop turns (rearmTimer below): a synchronous false→true is
    // coalesced by quickshell into a no-op and never touches the wire,
    // while a persisted false destroys the ext_idle_notification and the
    // later true re-creates it with the current timeout.
    property bool idleArmed: true
    // FileView loads async, but quickshell registers each IdleMonitor's
    // Wayland notification at construction with whatever `timeout` reads
    // then — and NEVER applies later timeout changes (proven on the
    // wire: no destroy, no re-request). So the monitors must stay
    // disabled until shell.json has been applied, or they'd count with
    // the QML defaults (300 s / 1800 s) forever.
    property bool idleLoaded: false

    FileView {
        path: Quickshell.env("HOME") + "/.config/selah/shell.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text()).idle
                if (typeof d.lock === "number" && d.lock > 0)
                    root.idleLockSeconds = d.lock
                // >= 0: sleep alone accepts 0, it is the "Never" chip
                if (typeof d.sleep === "number" && d.sleep >= 0)
                    root.idleSleepSeconds = d.sleep
            } catch (e) {
                console.log("Lock: shell.json parse", e)
            }
            // after the values, never before: the monitors arm on this
            root.idleLoaded = true
        }
        // unreadable file → keep the QML defaults and arm anyway; a
        // broken config must degrade to the default chain, not kill it
        onLoadFailed: root.idleLoaded = true
    }

    IdleMonitor {
        id: lockIdle
        timeout: root.idleLockSeconds
        enabled: root.idleArmed && root.idleLoaded
        // quickshell ignores timeout changes on a live notification —
        // this recreate is what makes a chip edit take effect on the wire
        onTimeoutChanged: if (enabled) root.rearmIdle()
        onIsIdleChanged: {
            if (isIdle && !root.locked && !Services.KeepAwake.active)
                root.beginLock()
        }
    }

    // ——————— idle suspend (stage three) ———————
    // QElapsedTimer is CLOCK_MONOTONIC, which freezes while the system
    // is suspended — this is the awake-time clock every "idle long
    // enough?" check below runs against. Wall time jumps across a nap,
    // this doesn't, which is what defuses the known Hyprland/hypridle
    // wake bug (hypridle#73): idle deadlines that expire during suspend
    // fire the instant the machine resumes, and a naive sleep stage
    // would lock-and-re-sleep it before you can type. Here that wake
    // reads ~0 s of awake-idle and is refused; the watchdog restarts
    // every countdown from the moment of wake instead.
    ElapsedTimer { id: awakeClock }

    // Fresh countdown for both monitors: a fresh ext_idle_notification
    // starts its timer at creation. The false→true must span two event
    // loop turns (see idleArmed above) or quickshell coalesces it into a
    // no-op and nothing is re-created at all.
    Timer {
        id: rearmTimer
        interval: 50
        onTriggered: root.idleArmed = true
    }

    function rearmIdle() {
        if (root.idleArmed) {
            root.idleArmed = false
            rearmTimer.restart()
        }
        Services.Screensaver.rearmIdle()
    }

    IdleMonitor {
        id: sleepIdle
        // timeout must be positive; the enabled flag below is what
        // "Never" turns off, the value never reaches 0 while enabled
        timeout: Math.max(root.idleSleepSeconds, 1)
        enabled: root.idleSleepSeconds > 0 && root.idleArmed && root.idleLoaded
        onTimeoutChanged: if (enabled) root.rearmIdle()
        onIsIdleChanged: {
            if (isIdle) root.trySleep()
            else root.lastActivityMs = awakeClock.elapsedMs()
        }
    }

    // Every gate is re-checked on each call — the watchdog poll below
    // invokes this at arbitrary times, not only at the exact timeout.
    function trySleep() {
        if (root.idleSleepSeconds <= 0) return            // "Never" chip
        if (Services.KeepAwake.active) return
        if (!sleepIdle.isIdle) return                     // fresh input, or a Wayland
                                                          // idle inhibitor (video)
        if (Date.now() < root.sleepBackoffUntil) return   // suspend refused recently
        // Awake-idle, not wall-idle (see awakeClock above). The 5 s
        // slack absorbs the event round-trip: our input timestamp lands
        // a hair after the compositor's, so the exact-timeout event can
        // read microseconds short of the target.
        if (awakeClock.elapsedMs() - root.lastActivityMs + 5000 < root.idleSleepSeconds * 1000)
            return
        // Ordering + safety: never sleep an unlocked session. Lock not
        // engaged yet → engage it now (beginLock() refuses without
        // assets/pam.d/passwd and drags us down with it — an unlocked
        // machine must stay awake).
        if (!root.locked && !root.beginLock()) return
        sleepGrace.running = true
    }

    // One beat before freezing userspace so the session-lock surface has
    // time to map over whatever was on screen. Re-checked when it lands:
    // input may have arrived during the grace.
    Timer {
        id: sleepGrace
        interval: 1000
        onTriggered: {
            if (!sleepIdle.isIdle || Services.KeepAwake.active) return
            if (!root.locked) return
            suspendProc.running = true
        }
    }

    Process {
        id: suspendProc
        command: ["systemctl", "suspend"]
        onExited: (code) => {
            // polkit denial, an active sleep inhibitor (fwupd, apt…) …
            if (code !== 0) {
                root.sleepBackoffUntil = Date.now() + 120000
                notifySuspendFailed.running = true
                return
            }
            // systemctl only comes back after resume, so this is the one
            // place that knows for certain that the machine just slept and
            // woke. Restarting the awake-idle baseline here is what makes
            // the retry net below safe: lastActivityMs is left at its
            // pre-sleep reading, the awake-idle age stays pinned past the
            // timeout, and every 15 s tick would call trySleep() again —
            // a suspend → immediate wake → suspend loop. That is not
            // hypothetical: 497 of them ran on 2026-11-27 between 09:37
            // and 23:52 (xHCI wakeup returns in ~3 s, so the resume
            // detector never saw a gap long enough to fire), and the
            // churn is what wedged hci0 into EBUSY on every scan.
            root.lastActivityMs = awakeClock.elapsedMs()
            root.rearmIdle()
            if (!root.locked) root.beginLock()
        }
    }

    Process {
        id: notifySuspendFailed
        command: ["hyprctl", "notify", "3", "6000", "rgba(ffcc66ee)",
                  "Idle sleep failed (systemctl suspend) — will retry in 2 min"]
    }

    // Wake watchdog + sleep safety net — one 15 s tick while the sleep
    // stage is configured. Two jobs:
    //  1. Resume detection: across a suspend the wall clock advances by
    //     interval + slept while the monotonic awakeClock advances by
    //     interval only — so the nap is measured directly rather than
    //     inferred from the tick being late. Then reset the awake-idle
    //     baseline, re-arm all three monitors (countdowns restart from
    //     wake instead of firing on deadlines that expired while frozen)
    //     and lock if the machine slept unlocked (lid closed mid-work:
    //     the before-sleep lock, delivered late but at wake).
    //  2. Retry net: a monitor can sit isIdle=true across a suspend
    //     with no new event for trySleep() to react to.
    property double lastWallAt: 0
    property double lastAwakeAt: 0
    Timer {
        interval: 15000
        repeat: true
        running: root.idleSleepSeconds > 0
        onTriggered: {
            const wall = Date.now()
            const awake = awakeClock.elapsedMs()
            // Sleep is the gap ONE clock covered and the other did not.
            // Across a tick the monotonic clock advanced by exactly the
            // interval (Qt timers are monotonic and freeze while
            // suspended) while the wall clock advanced by interval +
            // slept, so the difference is the nap itself. A busy event
            // loop delays both clocks by the same amount and reads 0
            // here, which is what the old "wall gap > interval + 5 s"
            // test could not tell apart from a normal tick.
            //
            // The old threshold needed 5 s of sleep before it fired, and
            // a ~3 s nap slid under it every single time: lastActivityMs
            // was never reset, trySleep() kept seeing a pre-sleep
            // awake-idle age, and the watchdog re-suspended on every
            // tick. Measure the nap instead of guessing at it.
            if (root.lastWallAt !== 0
                && (wall - root.lastWallAt) - (awake - root.lastAwakeAt) > 2000) {
                root.lastActivityMs = awake
                root.rearmIdle()
                if (!root.locked) root.beginLock()
            }
            root.lastWallAt = wall
            root.lastAwakeAt = awake
            root.trySleep()
        }
    }

    // The screensaver singleton can't see this root item, so the lock
    // state travels to it — see Screensaver.sessionLocked: past the
    // lock step of the chain the saver stays quiet.
    Binding {
        target: Services.Screensaver
        property: "sessionLocked"
        value: root.locked
    }

    // ——————— which layout is on show ———————
    // lock.style in settings.json — written by the preview row on
    // Settings ▸ Lock screen, read live, so the next lock picks the new
    // style up with no reload. Unknown values fall back to classic:
    // locking into a blank surface is the one failure this must not have.
    readonly property var styleComponent: {
        switch (Services.Settings.lockStyle) {
        case "card":     return compCard
        case "minimal":  return compMinimal
        case "center":   return compCenter
        case "magazine": return compMagazine
        default:         return compClassic
        }
    }

    Component { id: compClassic;  Lock.Classic  { lock: root } }
    Component { id: compCard;     Lock.Card     { lock: root } }
    Component { id: compMinimal;  Lock.Minimal  { lock: root } }
    Component { id: compCenter;   Lock.Center   { lock: root } }
    Component { id: compMagazine; Lock.Magazine { lock: root } }

    // one clock for every style — the date line and the settings preview
    // both read it through `lock.now`
    SystemClock { id: nowClock; precision: SystemClock.Minutes }
    readonly property date now: nowClock.date

    // Styles move the field, so its id lives inside the Loader — and
    // because WlSessionLockSurface instantiates its children in a
    // per-output component scope, that id is NOT visible from root scope
    // (a bare `styleLoader` here throws ReferenceError at runtime). The
    // Loader registers itself below; every focus request funnels through
    // the loaded component's focusField() instead.
    property var styleLoaderRef: null

    function focusPassword() {
        if (styleLoaderRef && styleLoaderRef.item && styleLoaderRef.item.focusField)
            styleLoaderRef.item.focusField()
    }

    function logEvent(event) {
        console.log("qs-lock " + new Date().toISOString() + " " + event)
    }

    function resetAuthenticationState() {
        auth.reset()
    }

    function beginLock() {
        // an exit/entrance animation still playing from a just-finished
        // unlock: kill it and its lock object so the fresh Loader
        // below starts clean
        if (exiting) {
            exitAnim.stop()
            enterAnim.stop()
            exiting = false
            lockLoader.active = false
        }
        // FAILSAFE gate (see LockAuth's FileView): never engage the lock
        // without assets/pam.d/passwd — a locked session that can't
        // authenticate is TTY-recovery-only.
        if (!auth.passwordConfigured) {
            logEvent("lock-denied: missing-pam")
            notifyMissingPam.running = true
            return false
        }

        resetAuthenticationState()
        lockRequested = true
        logEvent("lock-requested")
        // belt-and-suspenders: the gate above ran a few statements ago,
        // and the FileView watch flips passwordPamConfigured the moment
        // assets/pam.d/passwd appears/disappears — re-check immediately
        // before touching the compositor lock, so the Oct 20 crash-loop
        // class (show surfaces without an active/valid lock) can't come
        // back through a stale true here.
        if (!auth.passwordConfigured) {
            lockRequested = false
            logEvent("lock-denied: missing-pam (recheck)")
            notifyMissingPam.running = true
            return false
        }
        // Fresh WlSessionLock object per cycle (Loader below): a reused
        // one only ever maps its surfaces on the FIRST lock — the
        // second lock engages at the protocol level (locked=true,
        // auth works) but paints nothing. Destroying and recreating
        // the lock+surface objects is what the protocol expects.
        lockLoader.active = true
        if (lockLoader.item) lockLoader.item.locked = true
        // Armed only now, past both gate checks: arm() re-probes for the
        // fingerprint reader and starts that stack if there is one. It
        // comes AFTER sessionLock.locked = true so a failed recheck can
        // never leave an auth attempt running on an unlocked session.
        auth.arm()
        // The lock replaces the screensaver in the idle chain: kill the
        // pipes.sh runners so they don't keep burning CPU behind the
        // lock surface — their input loop can never see the keystrokes
        // now (they go to the lock), so nothing else would stop them.
        Services.Screensaver.stopRunner()
        // The compositor confirms the lock asynchronously. If it never
        // does, lockRequested must not sit true forever — see
        // lockAcquireWatch for what that zombie costs.
        lockAcquireWatch.restart()
        return true
    }

    // Style exit animations, run BEFORE the protocol unlock lands
    // (finishUnlock defers sessionLock.locked=false until onStopped).
    // Two modes, declared by the style via `exitMode`:
    //   "shrink" — the whole surface collapses toward the screen
    //     centre, fading as it goes (Center); its entrance is the
    //     exact reverse (enterAnim below: grows out of the centre).
    //   "fade" — fade out while settling down 18px: the reverse of
    //     the fade/rise entrances (Classic, Card, Magazine, Stacked).
    // Endpoints are bindings — evaluated when the animation starts.
    property bool exiting: false
    property bool exitShrink: false

    ParallelAnimation {
        id: exitAnim
        // Built-in Item.scale pivoted via transformOrigin: Center on
        // the loader (see styleLoader below) — shrinking converges
        // the whole surface onto the screen centre by construction.
        // (A Scale transform's origin binding does not reliably
        // resolve against the loader — that landed the entry at the
        // top-right; the built-in pivot cannot drift.)
        NumberAnimation {
            target: root.styleLoaderRef
            property: "scale"
            to: root.exitShrink ? 0.06 : 1
            duration: Services.Motion.emphasizedExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedAccelerate
        }
        // fade mode's settle-down rides the Translate slot's y when
        // not shrinking (transform[0], see styleLoader below)
        NumberAnimation {
            target: root.styleLoaderRef ? root.styleLoaderRef.transform[0] : null
            property: "y"
            to: root.exitShrink ? 0 : 18
            duration: Services.Motion.emphasizedExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedAccelerate
        }
        NumberAnimation {
            target: root.styleLoaderRef
            property: "opacity"
            to: 0
            duration: Services.Motion.emphasizedExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedAccelerate
        }
        onStopped: {
            root.exiting = false
            if (root.sessionLock) root.sessionLock.locked = false
            lockLoader.active = false
            root.logEvent("unlocked")
        }
    }

    // Shrink entrance — exitAnim played backwards (grows out of the
    // screen centre, emphasizedEnter + decelerate). Primed by
    // primeShrinkEnter() before the first frame commits.
    ParallelAnimation {
        id: enterAnim
        NumberAnimation {
            target: root.styleLoaderRef
            property: "scale"
            to: 1
            duration: Services.Motion.emphasizedEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedDecelerate
        }
        NumberAnimation {
            target: root.styleLoaderRef
            property: "opacity"
            to: 1
            duration: Services.Motion.emphasizedEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedDecelerate
        }
    }

    function startEnterAnim() { enterAnim.start() }

    function primeShrinkEnter() {
        if (!styleLoaderRef) return
        styleLoaderRef.opacity = 0
        styleLoaderRef.scale = 0.06
        const tr = styleLoaderRef.transform[0]
        if (tr) { tr.x = 0; tr.y = 0 }
    }

    function finishUnlock() {
        if (exiting) return
        if (!lockRequested && !(sessionLock && sessionLock.locked)) return

        lockRequested = false
        resetAuthenticationState()
        lockAcquireWatch.stop()
        lockRecoveryUsed = false
        const item = styleLoaderRef ? styleLoaderRef.item : null
        const mode = item ? (item.exitMode || (item.shrinkOnUnlock ? "shrink" : "")) : ""
        if (mode !== "") {
            // animate first, protocol-unlock when it lands (onStopped
            // above) — the session stays locked through the animation,
            // exactly like a morphing pill mode closing
            exitShrink = mode === "shrink"
            exiting = true
            exitAnim.start()
            return
        }
        // Unlock the PROTOCOL first: setting locked=false sends
        // ext_session_lock_v1.unlock_and_destroy — the only request that
        // actually releases the session. Destroying the object while it
        // is still locked (what this used to do, believing destruction
        // WAS the unlock) notifies the compositor of nothing: it keeps
        // the session locked with a frozen lock surface the desktop can't
        // get past, and quickshell's process-global lock manager keeps
        // the dead lock marked active, so every later lock fails with
        // "Failed to acquire session lock" until qs restarts. That pair
        // is the bug behind "recovery script after every single lock".
        if (sessionLock) sessionLock.locked = false
        lockLoader.active = false
        logEvent("unlocked")
    }

    // Thin on purpose: the guards that matter (already authenticating,
    // empty password, no live session) and the abort of a running
    // fingerprint attempt live in LockAuth.submit(). Typing takes over
    // from the reader there, so the field never has to know about it.
    function submitPassword(value) {
        if (!lockRequested) return
        auth.submit(value)
    }

    // lock-field retry button: restart the fingerprint stack after it
    // timed out / exhausted its scans and handed off to the password
    function retryFingerprint() {
        if (!lockRequested) return
        auth.retryFingerprint()
    }

    // Escape in the field: drop the transient "Authentication failed"
    // line. LockAuth decides what may be dismissed — the lockout notice
    // deliberately survives it.
    function clearFailure() {
        auth.clearFailure()
    }

    // The session lock itself, RECREATED every cycle: ext-session-lock
    // surfaces are single-use (a lock object destroyed on unlock, new
    // surfaces per acquisition), but a long-lived WlSessionLock object
    // in Quickshell 0.3 keeps its first surfaces — re-locking engaged
    // at the protocol level yet painted nothing ("works only once",
    // auth still succeeding blind). Loading a fresh lock here on
    // beginLock and destroying it on unlock is the protocol's own
    // lifecycle and sidesteps the stale-surface reuse entirely.
    Loader {
        id: lockLoader
        active: false
        sourceComponent: compSessionLock
    }

    Component {
        id: compSessionLock

        WlSessionLock {
            locked: false

            onLockStateChanged: {
                root.logEvent("session-locked=" + locked)

                if (locked) {
                    // `locked` only means the LOCAL manager took the
                    // lock; the compositor's confirmation is `secure`
                    // (see the header: "set to true once the compositor
                    // has confirmed all screens are covered"). Keep the
                    // watch armed until then — stopping it here reopened
                    // the hole where the compositor sends `finished`
                    // instead, quickshell releases the lock with NO
                    // lockStateChanged, and lockRequested sat true with
                    // no UI: the zombie state.
                    lockAcquireWatch.restart()
                    root.lockRecoveryUsed = false
                    // shrink styles grow in from the screen centre
                    // (the exit played backwards) — primed here so
                    // the first painted frame is already mid-morph
                    const it = root.styleLoaderRef ? root.styleLoaderRef.item : null
                    if (it && it.exitMode === "shrink") {
                        root.primeShrinkEnter()
                        root.startEnterAnim()
                    }
                    Qt.callLater(root.focusPassword)
                } else if (root.lockRequested && !root.lockTearingDown) {
                    // compositor dropped the lock under us — resync instead of
                    // leaving lockRequested stuck true, and tear the dead
                    // lock object down so the next beginLock starts fresh
                    root.lockRequested = false
                    root.resetAuthenticationState()
                    lockLoader.active = false
                }
            }

            // The compositor's `finished` (ext_session_lock_v1) arrives
            // here, NOT in onLockStateChanged: SessionLockManager emits
            // unlocked → this signal, and only THEN does WlSessionLock's
            // own unlock slot run — with no lockStateChanged at all.
            // Without this handler, a compositor-dropped lock left
            // lockRequested true with the surfaces already gone: the
            // zombie state the acquisition watchdog then had to clean
            // up 5 s later (or never, if the probe was skipped).
            onSecureStateChanged: {
                root.logEvent("session-secure=" + secure)

                if (secure) {
                    // compositor confirmed all screens covered — the
                    // lock is fully engaged; stand the watchdog down.
                    lockAcquireWatch.stop()
                    root.lockRecoveryUsed = false
                } else if (root.lockRequested && !root.lockTearingDown) {
                    // deferred: WlSessionLock's unlock slot is connected
                    // to this same signal AFTER this handler, so tearing
                    // down now would destroy the object while its
                    // manager still holds the lock (the destructor
                    // warning + a stranded session). Let the slot run
                    // first, then drop the loader for a fresh object on
                    // the next beginLock.
                    root.logEvent("lock-failed: compositor finished the lock; state reset")
                    root.lockRequested = false
                    root.resetAuthenticationState()
                    lockAcquireWatch.stop()
                    Qt.callLater(() => { lockLoader.active = false })
                }
            }

            WlSessionLockSurface {
                id: lockSurface
                // shows through while the wallpaper decodes, and is the whole
                // backdrop if there is no wallpaper set at all
                color: Services.Colors.background

                onVisibleChanged: {
                    if (visible) Qt.callLater(root.focusPassword)
                }

                // The chosen style draws the backdrop AND its layout; the
                // surface only supplies the canvas (and the fallback colour
                // while the wallpaper decodes). Focus requests reach the
                // field inside the component through root.focusPassword().
                Loader {
                    id: styleLoader
                    anchors.fill: parent
                    // exit/enter morph: built-in scale pivoted at
                    // Item.Center (the screen centre, since this
                    // loader fills the surface) — shrinking/growing
                    // converges there by construction. The lone
                    // Translate slot is for the fade mode's drift.
                    transformOrigin: Item.Center
                    transform: [ Translate { } ]
                    sourceComponent: root.styleComponent
                    onLoaded: {
                        if (item && item.exitMode === "shrink")
                            root.primeShrinkEnter()
                        if (item && root.lockRequested) Qt.callLater(item.focusField)
                    }
                    // hand root a scope-safe handle (see styleLoaderRef)
                    // + prime the shrink entrance HERE, before the
                    // surface's first frame commits — priming from
                    // onLockStateChanged (after the surface mapped)
                    // flashed one full-size frame first
                    Component.onCompleted: {
                        root.styleLoaderRef = styleLoader
                        if (item && item.exitMode === "shrink")
                            root.primeShrinkEnter()
                    }
                    Component.onDestruction: if (root.styleLoaderRef === styleLoader)
                        root.styleLoaderRef = null
                }

            }
        }
    }

    // ——————— auth ———————
    // Owns both PAM stacks (fingerprint first, password fallback), the
    // failsafe FileView gate on assets/pam.d/passwd, and every piece of
    // auth state that the bindings at the top of this file expose to the
    // styles. Deliberately a child of this file rather than a singleton:
    // the gate has to exist the instant LockScreen is constructed,
    // because the stranded-lock recovery below can reach beginLock()
    // before anything would ever have touched a lazily-created service.
    LockAuth {
        id: auth
        onUnlocked: root.finishUnlock()
        onRefocus: Qt.callLater(root.focusPassword)
    }

    // hyprland keeps the session lock after the locking client dies
    // (crash, or quickshell hot-reload while locked) — no UI to unlock
    // would be left. Re-engage immediately on start — same recovery
    // the lock plugin this file was adapted from (line 18) performs.
    //
    // Oct 20 incident: this used to jump straight to beginLock() while
    // the compositor still held the DEAD client's lock. hyprland then
    // DENIED the new lock request → quickshell FATAL "Tried to show
    // lockscreen surfaces without active lock" → the shell died on
    // every start, a full crash loop. The fix is ordering: wipe the
    // compositor's crashed-lock bookkeeping FIRST (clearCrashedLock,
    // stage two below), and only then re-engage. beginLock() here is
    // therefore never called directly anymore.
    Process {
        id: strandedLockCheck
        running: true
        command: ["python3", "-c",
            "import json,subprocess,sys;" +
            "m=json.loads(subprocess.run(['hyprctl','-j','monitors'],capture_output=True,text=True).stdout);" +
            "sys.exit(0 if any('LOCK' in (x.get('solitaryBlockedBy') or []) for x in m) else 1)"]
        onExited: exitCode => {
            if (exitCode !== 0 || root.locked) return
            if (root.lockRecoveryUsed) {
                root.logEvent("lock-stranded: recovery already tried this cycle; giving up until next lock")
                return
            }
            root.lockRecoveryUsed = true
            root.logEvent("lock-stranded: recovering")
            clearCrashedLock.running = true   // beginLock only AFTER the clear exits
        }
    }

    // Stage two of the stranded-lock recovery (see above): tell the
    // compositor to drop the dead client's lock state —
    // `hyprctl eval 'hl.clear_crashed_lockscreen()'` returns "ok" on
    // success — and only then re-engage the lock. If the clear fails
    // (older hyprland without the API, a deny) log it and still make a
    // best-effort beginLock(): the alternative is a session stranded on
    // a lock with no client, and beginLock's own PAM gate plus the
    // compositor's denial both fail safe from there.
    Process {
        id: clearCrashedLock
        command: ["hyprctl", "eval", "hl.clear_crashed_lockscreen()"]
        onExited: exitCode => {
            if (exitCode !== 0)
                root.logEvent("lock-stranded: clear-crashed-lockscreen failed code="
                    + exitCode + "; attempting beginLock anyway")
            root.beginLock()
        }
    }

    // ——————— lock acquisition watchdog ———————
    // beginLock() returns true once the request is SENT; the compositor's
    // confirmation comes later, and quickshell's failure paths ("Failed to
    // acquire session lock", compositor sends finished) emit no signal the
    // QML side can see. One failed lock used to leave lockRequested stuck
    // true forever: the shell reported "locked" while showing no lock UI,
    // the idle chain skipped (it checks !root.locked), Super+L answered
    // "already-locked" — a zombie-locked shell that only a qs restart
    // cleared. So after 5 s without confirmation, ask the compositor what
    // is actually going on (same probe as strandedLockCheck) and only then
    // touch state — never reset while the compositor may hold our lock,
    // which would fail OPEN.
    Timer {
        id: lockAcquireWatch
        interval: 5000
        onTriggered: {
            if (!root.lockRequested) return
            if (sessionLock && sessionLock.secure) return
            lockWatchProbe.running = true
        }
    }

    Process {
        id: lockWatchProbe
        command: ["python3", "-c",
            "import json,subprocess,sys;" +
            "try:" +
            " m=json.loads(subprocess.run(['hyprctl','-j','monitors'],capture_output=True,text=True,timeout=5).stdout)" +
            "except Exception:" +
            " sys.exit(2);" +   // probe failed: UNKNOWN — never reset on it
            "sys.exit(0 if any('LOCK' in (x.get('solitaryBlockedBy') or []) for x in m) else 1)"]
        onExited: exitCode => {
            if (!root.lockRequested) return
            if (sessionLock && sessionLock.secure) return

            if (exitCode === 2) {
                // hyprctl missing/timed out — we don't know the
                // compositor's state, so touch nothing: resetting on
                // a failed probe could tear down a lock the compositor
                // is holding (fail OPEN).
                root.logEvent("lock-watch: compositor probe failed; leaving lock alone")
                return
            }

            if (exitCode === 0) {
                if (sessionLock && sessionLock.locked) {
                    // compositor locked and the local lock object is
                    // alive: the confirmation is merely slow (first GL
                    // frame on this GPU). The lock UI and auth work off
                    // the local state, so the session is usable — wait.
                    root.logEvent("lock-watch: compositor locked, confirmation pending; leaving lock alone")
                    return
                }
                // compositor locked but WE hold no lock: a stranded lock
                // from a dead client. Recover — clear then re-engage —
                // but at most once per lock cycle.
                if (root.lockRecoveryUsed) {
                    root.logEvent("lock-failed: stranded compositor lock and recovery already used; state reset")
                    root.lockRequested = false
                    root.resetAuthenticationState()
                    lockLoader.active = false
                    return
                }
                root.lockRecoveryUsed = true
                root.logEvent("lock-stranded: recovering from failed lock")
                root.lockRequested = false
                root.resetAuthenticationState()
                lockLoader.active = false
                clearCrashedLock.running = true   // clear → beginLock
                return
            }

            // compositor not locked: nothing can fail open. Reset the
            // state machine cleanly so the next idle cycle (or Super+L)
            // starts from scratch instead of hitting "already-locked".
            root.logEvent("lock-failed: compositor never confirmed; state reset")
            root.lockRequested = false
            root.resetAuthenticationState()
            if (sessionLock) sessionLock.locked = false
            lockLoader.active = false
            // Second consecutive failure = quickshell's process-global
            // lock manager is poisoned (only a qs restart clears it —
            // see hyprlock-fix's step 4). Repair ONCE per process,
            // automatically: this is the "never run a script after
            // locking again" guarantee. lockRecoveryUsed survives a
            // failed lock (it is only cleared by a confirmed lock or a
            // real unlock), so attempt #2 escalates.
            if (root.lockRecoveryUsed && !root.lockAutoRepairUsed) {
                root.lockAutoRepairUsed = true
                root.logEvent("lock-failed: persistent — running hyprlock-fix fix (auto-repair)")
                lockAutoRepair.running = true
            } else {
                root.lockRecoveryUsed = true
            }
        }
    }

    // One-shot auto-repair: hyprlock-fix fix restarts qs with a derived
    // Wayland env when the log shows failed lock acquisitions. The
    // process dies with it; the new instance starts clean (and its own
    // stranded-lock check runs first).
    Process {
        id: lockAutoRepair
        command: ["hyprlock-fix", "fix"]
    }

    Process {
        id: notifyMissingPam
        command: ["hyprctl", "notify", "3", "6000", "rgba(ff5555ee)",
                  "Lock unavailable — assets/pam.d/passwd is missing (run qs-lock-pam to repair)"]
    }

    // Hyprland keybind entry point (Super+L)
    IpcHandler {
        target: "lock"

        function lock(): string {
            if (root.locked) return "already-locked"
            if (!root.beginLock()) return "missing-pam"
            return "ok"
        }

        // remote unlock: same path a successful password takes
        // (unlock protocol first, then tear the loader down)
        function unlock(): string {
            if (!root.locked && !root.lockRequested) return "not-locked"
            root.finishUnlock()
            return "unlocking"
        }

        // diagnostic: replay the watchdog's rearm path on demand
        function rearm(): string {
            root.rearmIdle()
            return "rearmed"
        }

        function status(): string {
            return JSON.stringify({
                locked: root.locked,
                requested: root.lockRequested,
                secure: !!(sessionLock && sessionLock.secure),
                passwordPam: root.passwordPamConfigured,
                fingerprintReady: auth.fingerprintReady,
                fingerprintActive: auth.fingerprintActive,
                authenticating: root.authenticatingPassword,
                failedAttempts: root.failedAttempts,
                sleepSeconds: root.idleSleepSeconds,
                sleepIdle: sleepIdle.isIdle,
                awakeIdleSeconds: Math.round((awakeClock.elapsedMs() - root.lastActivityMs) / 1000),
                idleArmed: root.idleArmed,
                lockIdleEnabled: lockIdle.enabled,
                lockIdleTimeout: lockIdle.timeout,
                sleepIdleEnabled: sleepIdle.enabled,
                sleepIdleTimeout: sleepIdle.timeout
            })
        }
    }
}
