import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland

import "../../Ui" as Ui
import "LockModel.js" as Model

Item {
    id: root

    required property var shell
    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
    // Runtime dir: a lock outlives a shell crash, not a logout or reboot.
    readonly property string statePath: Quickshell.env("XDG_RUNTIME_DIR") + "/kaizen-lock.json"

    property bool passwordPamConfigured: false
    property bool lockRequested: false
    property bool authenticating: false
    property string pendingPassword: ""
    property string enteredPassword: ""
    property string failureMessage: ""
    property int failedAttempts: 0
    property bool blanked: false
    property bool restorePending: false
    property bool restoring: false
    property int restoreRetries: 0
    property bool capsLock: false
    property bool capsLockStale: false

    readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure

    function status() {
        return {
            locked: locked,
            requested: lockRequested,
            secure: sessionLock.secure,
            passwordPam: passwordPamConfigured,
            authenticating: authenticating
        };
    }

    function authState() {
        return {
            lockRequested: lockRequested,
            authenticating: authenticating,
            pendingPassword: pendingPassword,
            enteredPassword: enteredPassword,
            failureMessage: failureMessage,
            failedAttempts: failedAttempts
        };
    }

    function applyAuthState(state) {
        lockRequested = state.lockRequested;
        authenticating = state.authenticating;
        pendingPassword = state.pendingPassword;
        enteredPassword = state.enteredPassword;
        failureMessage = state.failureMessage;
        failedAttempts = state.failedAttempts;
    }

    function beginLock() {
        var transition = Model.begin(authState(), passwordPamConfigured, locked);
        if (!transition.started)
            return false;
        if (locked)
            return true;

        applyAuthState(transition.state);
        sessionLock.locked = true;
        blankTimer.restart();
        readCapsLock();
        // For the layout bind's keycap.
        Qt.callLater(shell.menu.readBinds);
        return true;
    }

    // Caps Lock only changes on a key press, which the lock surface receives.
    function readCapsLock() {
        if (capsLockQuery.running)
            capsLockStale = true;
        else
            capsLockQuery.running = true;
    }

    // Takes over the lock a crashed shell left, where the compositor allows it.
    function restoreLock() {
        if (!restorePending || !passwordPamConfigured || !Ui.Compositor.replacesDeadLock)
            return;
        restorePending = false;
        restoring = true;
        restoreRetries = 0;
        beginLock();
    }

    function lockEnded() {
        var next = Model.ended(authState(), restoring, restoreRetries);
        if (next.retry) {
            restoreTimer.restart();
            return;
        }
        if (restoring)
            console.warn("lock: compositor refused the restored lock; screen stays locked without a lock surface");
        restoring = false;
        applyAuthState(next.state);
    }

    onLockRequestedChanged: stateFile.setText(JSON.stringify({
        locked: lockRequested
    }) + "\n")
    onPasswordPamConfiguredChanged: restoreLock()

    // Releases sessionLock before lockRequested, so `locked` re-reads it
    // released: Quickshell 0.3.2 emits no lockStateChanged on unlock
    // (quickshell#1230).
    // TODO: once a Quickshell release emits it, check whether the order is still needed.
    function finishUnlock() {
        if (passwordPam.active)
            passwordPam.abort();
        blankTimer.stop();
        sessionLock.locked = false;
        applyAuthState(Model.unlocked(authState()));
        wake();
    }

    function submitPassword(password) {
        var next = Model.submit(authState(), password);
        if (!next)
            return;
        applyAuthState(next);
        wake();

        if (!passwordPam.start())
            failAuthentication();
        else
            Qt.callLater(respondToPasswordPrompt);
    }

    function respondToPasswordPrompt() {
        if (!authenticating || !passwordPam.active || !passwordPam.responseRequired)
            return;
        passwordPam.respond(pendingPassword);
    }

    function failAuthentication() {
        if (!lockRequested)
            return;
        applyAuthState(Model.fail(authState()));
        wake();
    }

    // Repeated dpms-on forces a modeset and flashes the lock surface on every keypress.
    function dpms(on) {
        if (!Model.shouldSetDpms(dpmsProcess.running, blanked, on))
            return;
        blanked = !on;
        dpmsProcess.command = Ui.Compositor.dpms(on);
        dpmsProcess.running = true;
    }

    function wake() {
        dpms(true);
        if (lockRequested)
            blankTimer.restart();
    }

    function blank() {
        if (Model.shouldBlank(authState()))
            dpms(false);
    }

    WlSessionLock {
        id: sessionLock
        locked: false

        onLockStateChanged: {
            if (!locked && root.lockRequested)
                root.lockEnded();
        }
        onSecureStateChanged: {
            if (secure)
                root.restoring = false;
        }

        WlSessionLockSurface {
            color: root.shell.palette.bg

            LockView {
                anchors.fill: parent
                shell: root.shell
                authenticating: root.authenticating
                failureMessage: root.failureMessage
                password: root.enteredPassword
                inputEnabled: root.lockRequested
                capsLock: root.capsLock
                onPasswordEdited: function (value) {
                    root.enteredPassword = value;
                }
                onSubmitPassword: function (value) {
                    root.submitPassword(value);
                }
                onClearFailureRequested: root.failureMessage = ""
                onWakeRequested: root.wake()
                onKeyPressed: root.readCapsLock()
            }
        }
    }

    PamContext {
        id: passwordPam
        config: "kaizen-lock"
        user: root.userName

        onResponseRequiredChanged: root.respondToPasswordPrompt()
        onPamMessage: root.respondToPasswordPrompt()
        onCompleted: function (result) {
            root.authenticating = false;
            root.pendingPassword = "";
            if (!root.lockRequested)
                return;
            if (result === PamResult.Success)
                root.finishUnlock();
            else
                root.failAuthentication();
        }
        onError: root.failAuthentication()
    }

    Timer {
        id: blankTimer
        interval: 300000
        repeat: false
        onTriggered: root.blank()
    }

    // Retries outside the compositor's finished event.
    Timer {
        id: restoreTimer
        interval: 1000
        repeat: false
        onTriggered: {
            root.restoreRetries++;
            sessionLock.locked = true;
        }
    }

    Process {
        id: dpmsProcess
    }

    // niri and umbriel set every keyboard's LEDs from the seat's state.
    Process {
        id: capsLockQuery
        command: ["sh", "-c", "grep -qs '[1-9]' /sys/class/leds/*::capslock/brightness"]
        onExited: function (exitCode) {
            root.capsLock = exitCode === 0;
            if (root.capsLockStale) {
                root.capsLockStale = false;
                Qt.callLater(root.readCapsLock);
            }
        }
    }

    FileView {
        id: stateFile
        path: root.statePath
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                root.restorePending = JSON.parse(String(text() || "")).locked === true;
            } catch (error) {
                root.restorePending = false;
            }
            root.restoreLock();
        }
    }

    FileView {
        path: "/etc/pam.d/kaizen-lock"
        watchChanges: true
        printErrors: false
        onLoaded: root.passwordPamConfigured = true
        onLoadFailed: root.passwordPamConfigured = false
        onFileChanged: reload()
    }

    IpcHandler {
        target: "lock"

        function lock(): string {
            if (!root.passwordPamConfigured)
                return "missing-pam";
            return root.beginLock() ? "ok" : "failed";
        }

        function isLocked(): string {
            return root.locked ? "true" : "false";
        }

        function status(): string {
            return JSON.stringify(root.status());
        }
    }
}
