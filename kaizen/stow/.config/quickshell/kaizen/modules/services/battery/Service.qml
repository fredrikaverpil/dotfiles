import QtQuick
import Quickshell
import Quickshell.Io

import "../../../Ui" as Ui
import Quickshell.Services.UPower

import "BatteryModel.js" as Model

Item {
    id: root

    readonly property string statePath: Ui.Paths.state + "/power-profiles.json"
    readonly property int warnLevel: 25
    readonly property int lowLevel: 10
    readonly property int criticalLevel: 5

    readonly property var deviceStates: ({
            Charging: UPowerDeviceState.Charging,
            FullyCharged: UPowerDeviceState.FullyCharged,
            PendingCharge: UPowerDeviceState.PendingCharge
        })

    readonly property var device: UPower.displayDevice
    // displayDevice is an aggregate without a sysfs path or health.
    readonly property var cell: UPower.devices.values.find(dev => dev.isLaptopBattery) || null
    readonly property bool present: !!device && device.isPresent
    readonly property bool onBattery: UPower.onBattery
    // Not named `battery`: that would make `onBattery` its signal handler.
    readonly property var snapshot: ({
            state: present ? device.state : UPowerDeviceState.Unknown,
            fraction: present ? device.percentage : 0,
            rate: present ? device.changeRate : 0,
            onBattery: onBattery,
            timeToEmpty: present ? device.timeToEmpty : 0,
            timeToFull: present ? device.timeToFull : 0
        })

    readonly property int percentage: Model.percent(snapshot.fraction)
    readonly property string stateLabel: Model.status(snapshot, deviceStates, endThreshold)
    readonly property string icon: chargingPaused && !onBattery ? "󰏤" : Model.icon(snapshot, deviceStates, endThreshold)
    readonly property string chargeRole: onBattery ? levelRole(percentage) : chargingPaused ? "wood" : "fg"
    readonly property string timeRemaining: Model.timeRemaining(snapshot, deviceStates, endThreshold)
    readonly property string rate: present ? Model.formatRate(device.changeRate) : "--"
    readonly property string energy: present ? Model.formatEnergy(device.energy, device.energyCapacity) : "--"
    readonly property string health: cell ? Model.formatHealth(cell.healthSupported, cell.healthPercentage) : "--"

    property int startThreshold: 0
    property int endThreshold: 0
    property int cycles: 0
    readonly property string threshold: Model.formatThreshold(startThreshold, endThreshold)

    // A system unit (nix/shared/system/thinkpad.nix) that stops charging at the
    // current level; charging can throttle the CPU on some ThinkPads.
    readonly property string pauseUnit: "battery-pause-charging.service"
    property bool canPauseCharging: false
    property bool chargingPaused: false

    readonly property var profileValues: [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
    readonly property string profile: Model.profiles[profileValues.indexOf(PowerProfiles.profile)] || ""

    property bool stateLoaded: false
    property var savedProfiles: ({
            ac: "",
            battery: ""
        })

    // Any battery's palette role by these thresholds, a bluetooth device's too.
    function levelRole(level) {
        return Model.levelRole(level, warnLevel, lowLevel);
    }

    function refresh() {
        if (cell && !sysfs.running)
            sysfs.running = true;
        if (!pauseState.running)
            pauseState.running = true;
    }

    function setChargingPaused(on) {
        if (!canPauseCharging || pauseControl.running || (on && onBattery))
            return false;
        pauseControl.command = ["systemctl", on ? "start" : "stop", "--no-ask-password", pauseUnit];
        pauseControl.running = true;
        return true;
    }

    // Functions: a binding can read stale in a change handler.
    function source() {
        return onBattery ? "battery" : "ac";
    }

    function profiles() {
        return PowerProfiles.hasPerformanceProfile ? Model.profiles : Model.profiles.slice(0, 2);
    }

    function applyProfile(name) {
        if (profiles().indexOf(name) < 0)
            return false;
        PowerProfiles.profile = profileValues[Model.profiles.indexOf(name)];
        return true;
    }

    // Remembered per power source; the low-battery power saver is not.
    function setProfile(name) {
        if (!applyProfile(name))
            return false;
        savedProfiles = Model.withProfile(savedProfiles, source(), name);
        if (stateLoaded)
            stateFile.setText(Model.profilesText(savedProfiles));
        return true;
    }

    function restoreProfile() {
        if (stateLoaded && present)
            applyProfile(Model.profileFor(savedProfiles, source(), profiles()));
    }

    function checkLevel() {
        const next = Model.lowBattery(percentage, present && onBattery, persisted.notified, warnLevel, lowLevel, criticalLevel);
        persisted.notified = next.notified;
        if (next.notify === "")
            return;
        if (next.notify === "warn") {
            Quickshell.execDetached(["notify-send", "-a", "Battery", "-i", "battery-low-symbolic", "Battery low", percentage + "% remaining"]);
            return;
        }
        applyProfile("power-saver");
        const critical = next.notify === "critical";
        Quickshell.execDetached(["notify-send", "-a", "Battery", "-i", "battery-caution-symbolic", "-u", critical ? "critical" : "normal", critical ? "Battery critical" : "Battery low", percentage + "% remaining, switched to power saver"]);
    }

    function status() {
        return JSON.stringify({
            present: present,
            percentage: percentage,
            state: stateLabel,
            onBattery: onBattery,
            profile: profile,
            profiles: profiles(),
            chargingPaused: chargingPaused,
            threshold: {
                start: startThreshold,
                end: endThreshold
            }
        });
    }

    onPresentChanged: {
        refresh();
        restoreProfile();
        checkLevel();
    }
    onOnBatteryChanged: {
        restoreProfile();
        checkLevel();
        // A pause left in place would keep the battery from charging when
        // plugged in again.
        if (onBattery && chargingPaused)
            setChargingPaused(false);
    }
    onPercentageChanged: checkLevel()
    // Deferred until sysfs.workingDirectory follows the new cell.
    onCellChanged: Qt.callLater(refresh)

    Component.onCompleted: {
        stateFile.reload();
        pauseState.running = true;
    }

    Connections {
        target: PowerProfiles
        function onHasPerformanceProfileChanged() {
            root.restoreProfile();
        }
    }

    // Keeps a hot reload from repeating a delivered warning.
    PersistentProperties {
        id: persisted
        reloadableId: "battery"
        property string notified: ""
    }

    FileView {
        id: stateFile
        path: root.statePath
        atomicWrites: true
        printErrors: false
        onLoaded: {
            root.savedProfiles = Model.loadedProfiles(text());
            root.stateLoaded = true;
            root.restoreProfile();
        }
        onLoadFailed: {
            root.stateLoaded = true;
            root.restoreProfile();
        }
    }

    Process {
        id: sysfs
        workingDirectory: root.cell ? "/sys/class/power_supply/" + root.cell.nativePath : ""
        command: ["grep", "-sH", ".", "charge_control_start_threshold", "charge_control_end_threshold", "cycle_count"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const values = Model.parseSysfs(text);
                root.startThreshold = values.start;
                root.endThreshold = values.end;
                root.cycles = values.cycles;
            }
        }
    }

    Process {
        id: pauseState
        command: ["systemctl", "show", "--property=LoadState", "--property=ActiveState", root.pauseUnit]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const unit = Model.parseUnit(text);
                root.canPauseCharging = unit.loaded;
                root.chargingPaused = unit.active;
            }
        }
    }

    Process {
        id: pauseControl
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (text.trim() !== "")
                console.warn("battery: " + text.trim())
        }
        onExited: root.refresh()
    }
}
