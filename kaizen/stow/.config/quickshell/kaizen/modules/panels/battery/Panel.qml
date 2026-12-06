import QtQuick
import Quickshell.Io

import "../../../Ui" as Ui

Ui.Panel {
    id: root

    required property var service

    cardWidth: 400
    keyNavigation: true

    onShownChanged: if (shown)
        service.refresh()

    IpcHandler {
        target: "battery"

        function open(): void {
            root.open();
        }
        function close(): void {
            root.close();
        }
        function toggle(): void {
            root.toggle();
        }
        function status(): string {
            return root.service.status();
        }
        function setProfile(name: string): string {
            return root.service.setProfile(name) ? name : "unavailable";
        }
        function setChargingPaused(state: string): string {
            if (state !== "on" && state !== "off")
                return "usage: setChargingPaused on|off";
            return root.service.setChargingPaused(state === "on") ? state : "unavailable";
        }
        function toggleChargingPaused(): string {
            const on = !root.service.chargingPaused;
            return root.service.setChargingPaused(on) ? (on ? "on" : "off") : "unavailable";
        }
    }

    View {
        id: view
        shell: root.shell
        service: root.service
    }
}
