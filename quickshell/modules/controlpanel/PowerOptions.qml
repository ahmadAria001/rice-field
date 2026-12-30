import "../../components"
import "../../theme"
import QtQuick
import QtQuick.Layouts
import Quickshell.Io

// Power control. The four session actions live here, behind the single Power row in
// the dashboard and behind the bar's power button, so both entry points open the
// same panel instead of each drawing its own set of buttons.
GridLayout {
    id: root

    signal requestClose()

    columns: 2
    columnSpacing: 10
    rowSpacing: 10
    Layout.fillWidth: true

    Process {
        id: proc
    }

    component Action: Rectangle {
        id: tile

        required property string glyph
        required property string label
        property bool danger: false
        // Session actions that end the session need a hold, so a slip of the mouse
        // cannot restart or power off the machine.
        property bool hold: false
        property real holdProgress: 0

        readonly property int holdMs: 800

        signal triggered()

        function cancelHold() {
            holdAnim.stop();
            tile.holdProgress = 0;
        }

        Layout.fillWidth: true
        implicitHeight: 62
        radius: Theme.radiusSm
        color: tileMouse.containsMouse ? (tile.danger ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.18) : Theme.bodyTop) : Theme.bodyMid
        border.color: tileMouse.containsMouse && tile.danger ? Theme.danger : "transparent"
        border.width: Theme.borderWidth

        Rectangle {
            id: holdFill

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: tile.width * tile.holdProgress
            radius: Theme.radiusSm
            color: tile.danger ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.3) : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.26)
            visible: tile.holdProgress > 0
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 4

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: tile.glyph
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: tile.danger ? Theme.danger : Theme.ink
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: tile.label
                font.family: "sans-serif"
                font.pixelSize: Theme.fontSm
                color: tileMouse.containsMouse ? Theme.ink : Theme.inkFaint
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                visible: tile.hold
                text: "hold to confirm"
                font.family: "sans-serif"
                font.pixelSize: Theme.fontSm
                color: Theme.inkFaint
            }

        }

        NumberAnimation {
            id: holdAnim

            target: tile
            property: "holdProgress"
            from: 0
            to: 1
            duration: tile.holdMs
            easing.type: Easing.Linear
            onFinished: {
                tile.holdProgress = 0;
                tile.triggered();
            }
        }

        MouseArea {
            id: tileMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: {
                if (!tile.hold)
                    return ;
                tile.holdProgress = 0;
                holdAnim.restart();
            }
            onReleased: tile.cancelHold()
            onCanceled: tile.cancelHold()
            onExited: tile.cancelHold()
            onClicked: {
                if (!tile.hold)
                    tile.triggered();
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }

        Behavior on border.color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }

        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: tileMouse
        }

    }

    Action {
        glyph: ""
        label: "Lock"
        onTriggered: {
            // The Quickshell lock screen, not hyprlock: this rice replaced it.
            // Same call the SUPER+L bind makes, so both routes land on one lock.
            root.requestClose();
            proc.exec(["qs", "ipc", "call", "lockscreen", "lock"]);
        }
    }

    Action {
        glyph: "󰤄"
        label: "Sleep"
        hold: true
        onTriggered: {
            root.requestClose();
            proc.exec(["systemctl", "suspend"]);
        }
    }

    Action {
        glyph: "󰑓"
        label: "Restart"
        hold: true
        onTriggered: {
            root.requestClose();
            proc.exec(["systemctl", "reboot"]);
        }
    }

    Action {
        glyph: ""
        label: "Shut down"
        danger: true
        hold: true
        onTriggered: {
            root.requestClose();
            proc.exec(["systemctl", "poweroff"]);
        }
    }

}
