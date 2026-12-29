import "../../theme"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Capture. The three screenshots and the three extract modes (OCR, QR, colour pick)
// share one grid so the whole capture surface has a single home. Each tile closes the
// panel first and gives it a beat to fade out before the script takes over the pointer.
GridLayout {
    id: root

    signal requestClose()

    columns: 2
    columnSpacing: 10
    rowSpacing: 10
    Layout.fillWidth: true

    // The mode queued for after the panel hides.
    property string pendingMode: ""

    function capture(mode) {
        root.requestClose();
        pendingMode = mode;
        runTimer.restart();
    }

    Process {
        id: proc
    }

    Timer {
        id: runTimer

        interval: 200
        repeat: false
        onTriggered: {
            if (root.pendingMode !== "")
                proc.exec([Quickshell.env("HOME") + "/.config/quickshell/scripts/screenshot.sh", root.pendingMode]);
            root.pendingMode = "";
        }
    }

    component Action: Rectangle {
        id: tile

        required property string glyph
        required property string label
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 62
        radius: Theme.radiusSm
        color: tileMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid
        border.color: tileMouse.containsMouse ? Theme.accent : "transparent"
        border.width: Theme.borderWidth

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 4

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: tile.glyph
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: tileMouse.containsMouse ? Theme.accent : Theme.ink
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: tile.label
                font.family: "sans-serif"
                font.pixelSize: Theme.fontSm
                color: tileMouse.containsMouse ? Theme.ink : Theme.inkFaint
            }

        }

        MouseArea {
            id: tileMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tile.triggered()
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

    }

    Action {
        glyph: "󰆟"
        label: "Area"
        onTriggered: root.capture("area")
    }

    Action {
        glyph: "󰖯"
        label: "Window"
        onTriggered: root.capture("window")
    }

    Action {
        glyph: "󰹑"
        label: "Screen"
        onTriggered: root.capture("screen")
    }

    Action {
        glyph: "󱄽"
        label: "OCR"
        onTriggered: root.capture("ocr")
    }

    Action {
        glyph: "󰐲"
        label: "QR"
        onTriggered: root.capture("qr")
    }

    Action {
        glyph: "󰈋"
        label: "Colour"
        onTriggered: root.capture("color")
    }

}
