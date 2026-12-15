import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell

import "../../../Ui" as Ui
import "../NotificationLogic.js" as NotificationLogic
import "../../../Ui/Time.js" as Time

Rectangle {
    id: root

    required property var palette // qmllint disable property-override
    property var row: ({})
    property var notification: null
    property bool toast: false
    // What a held card's time is read against.
    property date now: new Date()
    // Animations run only while the card is on screen.
    property bool animated: toast
    property bool selectable: false
    property bool selected: false
    property int selectedButton: -1
    property int duration: 0
    property bool hovered: hoverHandler.hovered
    property real remaining: 1.0

    signal closeRequested
    signal invokeRequested
    signal actionRequested(var action)
    signal expired

    readonly property string app: String(row.app || "")
    readonly property string appIcon: String(row.appIcon || "")
    readonly property string summary: String(row.summary || "")
    readonly property string body: String(row.body || "")
    readonly property string image: String(row.image || "")
    readonly property string ruleIcon: String(row.icon || "")
    readonly property string ruleBadgeIcon: String(row.badgeIcon || "")
    readonly property string badgeEmoji: String(row.badgeEmoji || "")
    readonly property real perimeter: 2 * (width + height)
    readonly property int urgency: Number(row.urgency)
    readonly property var buttons: NotificationLogic.buttons(notification ? notification.actions : [], row.actions)
    readonly property color accent: urgency === 2 ? palette.rose : (urgency === 0 ? palette.off : palette.fg)
    // A rule's border colour takes the place of the urgency's.
    readonly property color tint: palette[String(row.border || "")] ?? accent
    // The still border: a rule's colour, rose when critical, else `dim` as every card's (style.md › Palette).
    readonly property color outline: palette[String(row.border || "")] ?? (urgency === 2 ? palette.rose : palette.dim)
    readonly property bool orbiting: animated && row.animation === "orbit"
    readonly property bool beating: animated && row.animation === "heartbeat"
    readonly property bool glowing: animated && row.animation === "glow"
    readonly property bool striking: animated && row.animation === "lightning"
    readonly property bool ringing: animated && row.animation === "alarm"
    readonly property bool scanning: animated && row.animation === "scan"
    // A rule's icon takes the notification's place, which moves to the badge;
    // a rule's badge icon takes the badge's, leaving the notification's in place;
    // a rule's badge emoji takes the badge's over either.
    readonly property string icon: ruleIcon || ownIcon
    readonly property string badge: ruleBadgeIcon || (ruleIcon ? ownIcon : "")
    readonly property string ownIcon: {
        if (image)
            return NotificationLogic.imageSource(image);
        if (!appIcon)
            return "";
        if (appIcon.indexOf("file://") === 0 || appIcon.indexOf("image://") === 0)
            return appIcon;
        if (appIcon.charAt(0) === "/")
            return "file://" + appIcon;
        return Quickshell.iconPath(appIcon, true);
    }

    width: 400
    implicitHeight: content.implicitHeight + 24
    radius: 8
    color: activeFocus || selected ? palette.sel : palette.bg
    border.color: outline
    border.width: 1
    // A glowing or ringing card draws outside itself, over the cards beside it.
    clip: !glowing && !ringing
    z: glowing || ringing ? 1 : 0
    // A ringing card rocks on its bottom edge.
    transform: Rotation {
        origin.x: root.width / 2
        origin.y: root.height
        angle: root.ringing ? alarm.tilt : 0
    }

    activeFocusOnTab: selectable
    Keys.onPressed: function (event) {
        if (!root.selectable || event.key !== Qt.Key_Backspace)
            return;
        root.closeRequested();
        event.accepted = true;
    }

    HoverHandler {
        id: hoverHandler
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function (mouse) {
            if (mouse.button === Qt.RightButton)
                root.closeRequested();
            else
                root.invokeRequested();
        }
    }

    // A thicker dash on the border, travelling its perimeter. Dash and gap are in
    // stroke widths; the gap exceeds the perimeter, so the dash laps alone, with a pause.
    // The lap is timed by the wall clock, so every orbiting card laps in step.
    Shape {
        id: orbit
        readonly property real thickness: 3
        readonly property real dash: 56 / thickness
        readonly property real period: dash + (root.perimeter + 300) / thickness
        readonly property int lap: 3600
        anchors.fill: parent
        visible: root.orbiting
        layer.enabled: visible
        layer.samples: 4

        ShapePath {
            id: orbitPath
            strokeColor: root.tint
            strokeWidth: orbit.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            strokeStyle: ShapePath.DashLine
            dashPattern: [orbit.dash, orbit.period - orbit.dash]

            PathRectangle {
                x: 1.5
                y: 1.5
                width: root.width - 3
                height: root.height - 3
                radius: 6.5
            }
        }

        FrameAnimation {
            running: orbit.visible
            onTriggered: orbitPath.dashOffset = -(Date.now() % orbit.lap) / orbit.lap * orbit.period
        }
    }

    // Halos layered below the card, so only what is outside it shows: a faint
    // ambient one, a wide bloom breathing around a hot core that brightens on
    // each breath, and a flare on arrival that settles into the breathing. The
    // breath is timed by the wall clock, so every glowing card breathes in step,
    // and the flare by the arrival, so rebuilt delegates do not replay it.
    Item {
        id: glow
        property real level: 0
        property real flare: 0
        anchors.fill: parent
        z: -1
        visible: root.glowing

        RectangularShadow {
            anchors.fill: parent
            radius: root.radius
            color: root.tint
            blur: 56
            opacity: 0.18 + 0.1 * glow.level
        }

        RectangularShadow {
            anchors.fill: parent
            radius: root.radius
            color: root.tint
            blur: 18 + 18 * glow.level + 48 * glow.flare
            spread: 4 * glow.level + 10 * glow.flare
            opacity: Math.min(1, 0.35 + 0.45 * glow.level + 0.5 * glow.flare)
        }

        RectangularShadow {
            anchors.fill: parent
            radius: root.radius
            color: Qt.lighter(root.tint, 1 + 0.3 * glow.level)
            blur: 6 + 4 * glow.level
            spread: 1
            opacity: 0.6 + 0.4 * glow.level
        }

        FrameAnimation {
            running: glow.visible
            onTriggered: {
                const now = Date.now();
                glow.level = NotificationLogic.glow(now);
                glow.flare = NotificationLogic.glowFlare(now - Number(root.row.timestamp));
            }
        }
    }

    // A thicker border fading in and out on the heartbeat. Timed by the wall
    // clock, so every beating card beats in step.
    Rectangle {
        id: heartbeat
        anchors.fill: parent
        visible: root.beating
        radius: root.radius
        color: "transparent"
        border.color: root.tint
        border.width: 3

        FrameAnimation {
            running: heartbeat.visible
            onTriggered: heartbeat.opacity = NotificationLogic.heartbeat(Date.now())
        }
    }

    // A jagged bolt striking across the card, over its border and content, and
    // lighting the card. Timed by the wall clock, so every striking card
    // strikes in step, with the same bolt.
    Item {
        id: lightning
        property real level: 0
        property int strike: 0
        readonly property var bolt: NotificationLogic.bolt(strike)
        readonly property var trunk: onCard(bolt.trunk)
        readonly property var fork: onCard(bolt.fork)
        readonly property color core: Qt.lighter(root.tint, 1.8)
        readonly property color halo: Qt.alpha(root.tint, 0.5)

        function onCard(points) {
            return points.map(point => Qt.point(point.x * width, point.y * height));
        }
        anchors.fill: parent
        z: 1
        visible: root.striking
        opacity: level

        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: root.tint
            opacity: 0.15
        }

        // Halos around white-hot cores, the fork thinner than the trunk.
        Shape {
            anchors.fill: parent
            layer.enabled: lightning.visible
            layer.samples: 4

            BoltPath {
                strokeColor: lightning.halo
                strokeWidth: 7
                points: lightning.trunk
            }

            BoltPath {
                strokeColor: lightning.halo
                strokeWidth: 5
                points: lightning.fork
            }

            BoltPath {
                strokeColor: lightning.core
                strokeWidth: 2
                points: lightning.trunk
            }

            BoltPath {
                strokeColor: lightning.core
                strokeWidth: 1.5
                points: lightning.fork
            }
        }

        FrameAnimation {
            running: lightning.visible
            onTriggered: {
                const now = Date.now();
                lightning.level = NotificationLogic.lightning(now);
                lightning.strike = Math.floor(now / NotificationLogic.lightningPeriod);
            }
        }
    }

    // An old alarm clock: the card rocks as the hammer swings between its bells,
    // and each burst sends a ring out from it, below the card so only what is
    // outside it shows, held level as the card rocks. It holds still under the
    // pointer or the selection, so its buttons stay put. Timed by the wall
    // clock, so every ringing card rings in step.
    Item {
        id: alarm
        property real tilt: 0
        property var rings: []
        anchors.fill: parent
        z: -1
        visible: root.ringing
        transform: Rotation {
            origin.x: alarm.width / 2
            origin.y: alarm.height
            angle: -alarm.tilt
        }

        Repeater {
            model: NotificationLogic.alarmBursts.length

            delegate: Rectangle {
                required property int index
                readonly property real progress: alarm.rings[index] ?? -1
                // Eases out, as a sound fading with distance.
                readonly property real reach: 40 * (1 - Math.pow(1 - progress, 3))

                anchors.fill: parent
                anchors.margins: -reach
                visible: progress >= 0
                radius: root.radius + reach
                color: "transparent"
                border.color: root.tint
                border.width: 3 - 2 * progress
                opacity: 0.9 * (1 - progress) * (1 - progress)
            }
        }

        FrameAnimation {
            running: alarm.visible
            onTriggered: {
                const now = Date.now();
                const still = root.hovered || root.selected || root.activeFocus;
                alarm.tilt = still ? 0 : 1.5 * NotificationLogic.alarmRattle(now);
                alarm.rings = NotificationLogic.alarmBursts.map((at, i) => NotificationLogic.alarmRing(now, i));
            }
        }
    }

    // An X-ray scanner: a beam sweeps the card, over its content, and in its
    // wake the traffic shows through as bytes, under the content, fading out
    // behind it. Both stay inside the card's border. Timed by the wall
    // clock, so every scanning card sweeps in step, with the same bytes.
    Item {
        id: scan
        property real progress: -1
        property int sweep: 0
        readonly property real wake: 140
        readonly property real beamX: progress * (width + wake)
        anchors.fill: parent
        anchors.margins: root.border.width
        visible: root.scanning && progress >= 0
        layer.enabled: visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: scanMask
        }

        Item {
            x: scan.beamX - scan.wake
            width: scan.wake
            height: parent.height
            clip: true

            Text {
                x: -parent.x
                width: scan.width
                height: scan.height
                topPadding: 4
                leftPadding: 6
                text: NotificationLogic.scanBytes(scan.sweep, Math.ceil(scan.height / 12), Math.ceil(scan.width / 18))
                color: root.tint
                opacity: 0.6
                font.family: Ui.Fonts.mono
                font.pixelSize: 10
            }

            // The tint washing the wake, strongest at the beam.
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0
                        color: Qt.alpha(root.tint, 0)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(root.tint, 0.22)
                    }
                }
            }

            // Hides the older bytes under the card's own colour.
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0
                        color: root.color
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(root.color, 0)
                    }
                }
            }
        }

        FrameAnimation {
            running: root.scanning
            onTriggered: {
                const now = Date.now();
                scan.progress = NotificationLogic.scan(now);
                scan.sweep = Math.floor(now / NotificationLogic.scanPeriod);
            }
        }
    }

    Item {
        id: scanBeam
        anchors.fill: scan
        z: 1
        visible: scan.visible
        layer.enabled: visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: scanMask
        }

        // A halo around a white-hot core.
        Rectangle {
            x: scan.beamX - width / 2
            width: 18
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: Qt.alpha(root.tint, 0)
                }
                GradientStop {
                    position: 0.5
                    color: Qt.alpha(root.tint, 0.6)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(root.tint, 0)
                }
            }
        }

        Rectangle {
            x: scan.beamX - width / 2
            width: 2
            height: parent.height
            color: Qt.lighter(root.tint, 1.7)
        }
    }

    Rectangle {
        id: scanMask
        width: scan.width
        height: scan.height
        radius: root.radius - root.border.width
        visible: false
        layer.enabled: root.scanning
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Image {
                id: iconImage
                // The badge's icon stands in once the notification's own cannot load.
                property bool fellBack: false
                Layout.preferredWidth: visible ? 40 : 0
                Layout.preferredHeight: visible ? 40 : 0
                visible: (root.icon.length > 0 || fellBack) && status !== Image.Error
                source: fellBack ? root.badge : root.icon
                onStatusChanged: {
                    if (status === Image.Error && !fellBack && !root.ruleIcon && root.badge.length > 0)
                        fellBack = true;
                }
                sourceSize.width: 80
                sourceSize.height: 80
                fillMode: Image.PreserveAspectFit
                asynchronous: true

                // Ringed in the card's colour to set it apart from the icon.
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: -5
                    width: 22
                    height: 22
                    radius: 11
                    color: root.color
                    visible: !iconImage.fellBack && (root.badgeEmoji.length > 0 || (root.badge.length > 0 && badgeImage.status !== Image.Error))

                    Image {
                        id: badgeImage
                        visible: root.badgeEmoji.length === 0
                        anchors.fill: parent
                        anchors.margins: 2
                        source: root.badge
                        sourceSize.width: 36
                        sourceSize.height: 36
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.badgeEmoji.length > 0
                        text: root.badgeEmoji
                        textFormat: Text.PlainText
                        font.family: "Noto Color Emoji"
                        font.pixelSize: 13
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    Layout.fillWidth: true
                    text: root.summary || root.app
                    textFormat: Text.PlainText
                    color: root.palette.fg
                    font.family: Ui.Fonts.mono
                    font.pixelSize: 14
                    font.bold: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.body.length > 0
                    text: root.body
                    textFormat: Text.PlainText
                    color: root.palette.off
                    font.family: Ui.Fonts.mono
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                    maximumLineCount: root.toast ? 3 : 8
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: !root.toast && Number(root.row.timestamp) > 0
                    text: Time.stamp(new Date(Number(root.row.timestamp)), root.now)
                    color: root.palette.off
                    font.family: Ui.Fonts.mono
                    font.pixelSize: 11
                }
            }

            Rectangle {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                radius: 4
                color: closeArea.containsMouse ? root.palette.sel : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: root.palette.off
                    font.pixelSize: 18
                }

                MouseArea {
                    id: closeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.buttons.length > 0
            spacing: 6

            Repeater {
                model: root.buttons

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    implicitWidth: actionLabel.implicitWidth + 16
                    implicitHeight: 26
                    radius: 4
                    color: actionArea.containsMouse || activeFocus ? root.palette.sel : "transparent"
                    border.color: index === root.selectedButton || activeFocus ? root.palette.fg : root.palette.dim
                    border.width: 1

                    activeFocusOnTab: root.selectable
                    Keys.onReturnPressed: root.actionRequested(modelData)
                    Keys.onEnterPressed: root.actionRequested(modelData)
                    Keys.onSpacePressed: root.actionRequested(modelData)

                    Text {
                        id: actionLabel
                        anchors.centerIn: parent
                        text: modelData.text
                        textFormat: Text.PlainText
                        color: root.palette.fg
                        font.family: Ui.Fonts.mono
                        font.pixelSize: 12
                    }

                    MouseArea {
                        id: actionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.actionRequested(modelData)
                    }
                }
            }
        }
    }

    // Aligned with the content, centered in the bottom padding.
    Rectangle {
        anchors.left: content.left
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (content.anchors.bottomMargin - height) / 2
        width: content.width * root.remaining
        height: root.toast && root.duration > 0 ? 2 : 0
        color: root.tint
    }

    Timer {
        interval: 50
        repeat: true
        running: root.toast && root.duration > 0 && !root.hovered && !root.selected
        onTriggered: {
            root.remaining -= interval / root.duration;
            if (root.remaining <= 0) {
                root.remaining = 0;
                root.expired();
            }
        }
    }

    component BoltPath: ShapePath {
        property alias points: polyline.path

        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.MiterJoin

        PathPolyline {
            id: polyline
        }
    }
}
