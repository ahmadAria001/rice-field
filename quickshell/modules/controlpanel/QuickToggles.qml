import "../../components"
import "../../theme"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

GridLayout {
    id: root

    property bool wifiEnabled: false
    property string wifiSsid: "Disconnected"
    property bool btEnabled: false
    property string btDevice: "Off"
    property bool nightLightEnabled: false
    property bool caffeineEnabled: false

    signal requestClose()
    signal openWallpapers()
    signal openWifi()
    signal openBluetooth()
    signal openCapture()

    function refreshNetwork() {
        netProc.exec(["sh", "-c", "echo WIFI:$(nmcli -t -f WIFI g 2>/dev/null); echo SSID:$(nmcli -t -f active,ssid dev wifi 2>/dev/null | grep '^yes:' | cut -d: -f2)"]);
    }

    function refreshBluetooth() {
        btProc.exec(["sh", "-c", "echo POWER:$(bluetoothctl show 2>/dev/null | grep 'Powered:' | awk '{print $2}'); echo DEV:$(bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d' ' -f3-)"]);
    }

    columns: 2
    columnSpacing: 10
    rowSpacing: 10
    Layout.fillWidth: true
    Component.onCompleted: {
        refreshNetwork();
        refreshBluetooth();
    }

    IdleInhibitor {
        enabled: root.caffeineEnabled
    }

    Timer {
        interval: 5000
        running: root.visible
        repeat: true
        onTriggered: {
            root.refreshNetwork();
            root.refreshBluetooth();
        }
    }

    Process {
        id: netProc

        stdout: SplitParser {
            onRead: (data) => {
                var lines = data.trim().split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var l = lines[i];
                    if (l.startsWith("WIFI:")) {
                        root.wifiEnabled = (l.substring(5).trim() === "enabled");
                    } else if (l.startsWith("SSID:")) {
                        var ssid = l.substring(5).trim();
                        root.wifiSsid = ssid !== "" ? ssid : (root.wifiEnabled ? "Disconnected" : "Off");
                    }
                }
            }
        }

    }

    Process {
        id: btProc

        stdout: SplitParser {
            onRead: (data) => {
                var lines = data.trim().split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var l = lines[i];
                    if (l.startsWith("POWER:")) {
                        root.btEnabled = (l.substring(6).trim() === "yes");
                    } else if (l.startsWith("DEV:")) {
                        var dev = l.substring(4).trim();
                        root.btDevice = dev !== "" ? dev : (root.btEnabled ? "On" : "Off");
                    }
                }
            }
        }

    }

    Process {
        id: execProc
    }

    Process {
        id: screenshotProc
    }

    Timer {
        id: screenshotTimer

        interval: 200
        repeat: false
        onTriggered: {
            screenshotProc.exec([Quickshell.env("HOME") + "/.config/quickshell/scripts/screenshot.sh", "area"]);
        }
    }

    // Toggle 1: Wi-Fi
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: root.wifiEnabled ? Theme.accent : (wifiMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            spacing: 8

            // Clickable toggle area (icon + text)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    Text {
                        text: root.wifiEnabled ? "󰤨" : "󰤮"
                        font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontXl
                        color: root.wifiEnabled ? Theme.bodyLow : Theme.ink
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: "Wi-Fi"
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontMd
                            font.bold: true
                            color: root.wifiEnabled ? Theme.bodyLow : Theme.ink
                        }

                        Text {
                            text: root.wifiSsid
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontSm
                            color: root.wifiEnabled ? Theme.glass : Theme.inkFaint
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                MouseArea {
                    id: wifiMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var target = root.wifiEnabled ? "off" : "on";
                        execProc.exec(["nmcli", "radio", "wifi", target]);
                        root.wifiEnabled = !root.wifiEnabled;
                        root.refreshNetwork();
                    }
                }
            }

            // Drill-down button to network list
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.radiusSm
                color: wifiDrillMouse.containsMouse ? (root.wifiEnabled ? Qt.rgba(Theme.edge.r, Theme.edge.g, Theme.edge.b, 0.2) : Theme.bodyTop) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅂"
                    font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                    font.pixelSize: Theme.fontMd
                    color: root.wifiEnabled ? Theme.bodyLow : Theme.inkFaint
                }

                MouseArea {
                    id: wifiDrillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openWifi()
                }
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }
        }

        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: wifiMouse
        }
    }

    // Toggle 2: Bluetooth
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: root.btEnabled ? Theme.accent : (btMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            spacing: 8

            // Clickable toggle area (icon + text)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    Text {
                        text: root.btEnabled ? "󰂯" : "󰂲"
                        font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontXl
                        color: root.btEnabled ? Theme.bodyLow : Theme.ink
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: "Bluetooth"
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontMd
                            font.bold: true
                            color: root.btEnabled ? Theme.bodyLow : Theme.ink
                        }

                        Text {
                            text: root.btDevice
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontSm
                            color: root.btEnabled ? Theme.glass : Theme.inkFaint
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                MouseArea {
                    id: btMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var target = root.btEnabled ? "off" : "on";
                        execProc.exec(["bluetoothctl", "power", target]);
                        root.btEnabled = !root.btEnabled;
                        root.refreshBluetooth();
                    }
                }
            }

            // Drill-down button to device list
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.radiusSm
                color: btDrillMouse.containsMouse ? (root.btEnabled ? Qt.rgba(Theme.edge.r, Theme.edge.g, Theme.edge.b, 0.2) : Theme.bodyTop) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅂"
                    font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                    font.pixelSize: Theme.fontMd
                    color: root.btEnabled ? Theme.bodyLow : Theme.inkFaint
                }

                MouseArea {
                    id: btDrillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openBluetooth()
                }
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }
        }

        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: btMouse
        }
    }

    // Toggle 3: Night Light
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: root.nightLightEnabled ? Theme.accent : (nlMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: "󰖔"
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: root.nightLightEnabled ? Theme.bodyLow : Theme.ink
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: "Night Light"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontMd
                    font.bold: true
                    color: root.nightLightEnabled ? Theme.bodyLow : Theme.ink
                }

                Text {
                    text: root.nightLightEnabled ? "Warm" : "Off"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontSm
                    color: root.nightLightEnabled ? Theme.glass : Theme.inkFaint
                }

            }

        }

        MouseArea {
            id: nlMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.nightLightEnabled = !root.nightLightEnabled;
                if (root.nightLightEnabled)
                    execProc.exec(["sh", "-c", "command -v hyprsunset >/dev/null && hyprsunset -t 4500 &"]);
                else
                    execProc.exec(["sh", "-c", "pkill -f hyprsunset 2>/dev/null || true"]);
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }


        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: nlMouse
        }
    }

    // Toggle 4: Caffeine / Idle Inhibitor
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: root.caffeineEnabled ? Theme.accent : (caffMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: "󰅶"
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: root.caffeineEnabled ? Theme.bodyLow : Theme.ink
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: "Caffeine"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontMd
                    font.bold: true
                    color: root.caffeineEnabled ? Theme.bodyLow : Theme.ink
                }

                Text {
                    text: root.caffeineEnabled ? "Awake" : "Off"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontSm
                    color: root.caffeineEnabled ? Theme.glass : Theme.inkFaint
                }

            }

        }

        MouseArea {
            id: caffMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.caffeineEnabled = !root.caffeineEnabled;
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }


        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: caffMouse
        }
    }

    // Toggle 5: Do Not Disturb
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: Theme.dndEnabled ? Theme.accent : (dndMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: Theme.dndEnabled ? "󰂛" : "󰂚"
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: Theme.dndEnabled ? Theme.bodyLow : Theme.ink
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: "Do Not Disturb"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontMd
                    font.bold: true
                    color: Theme.dndEnabled ? Theme.bodyLow : Theme.ink
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: Theme.dndEnabled ? "Silenced" : "Normal"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontSm
                    color: Theme.dndEnabled ? Theme.glass : Theme.inkFaint
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

            }

        }

        MouseArea {
            id: dndMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Theme.dndEnabled = !Theme.dndEnabled;
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }


        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: dndMouse
        }
    }

    // Toggle 6: Screenshot
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusSm
        color: screenshotMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            spacing: 8

            // Clickable capture area (icon + text)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    Text {
                        text: "󰄀"
                        font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontXl
                        color: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: "Screenshot"
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontMd
                            font.bold: true
                            color: Theme.ink
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "Capture area"
                            font.family: "sans-serif"
                            font.pixelSize: Theme.fontSm
                            color: Theme.inkFaint
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                    }
                }

                MouseArea {
                    id: screenshotMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        screenshotTimer.restart();
                        root.requestClose();
                    }
                }
            }

            // Drill-down button to the rest of the capture modes
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.radiusSm
                color: screenshotDrillMouse.containsMouse ? Theme.bodyTop : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅂"
                    font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                    font.pixelSize: Theme.fontMd
                    color: Theme.inkFaint
                }

                MouseArea {
                    id: screenshotDrillMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openCapture()
                }
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }


        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: screenshotMouse
        }
    }

    // Toggle 7: Wallpaper Selector
    Rectangle {
        Layout.fillWidth: true
        Layout.columnSpan: 2
        implicitHeight: 46
        radius: Theme.radiusSm
        color: wpMouse.containsMouse ? Theme.bodyTop : Theme.bodyMid

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            Text {
                text: "󰸉"
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontXl
                color: Theme.accent
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: "Wallpaper"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontMd
                    font.bold: true
                    color: Theme.ink
                }

                Text {
                    text: "Select desktop background"
                    font.family: "sans-serif"
                    font.pixelSize: Theme.fontSm
                    color: Theme.inkFaint
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

            }

            Text {
                text: "󰅂"
                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                font.pixelSize: Theme.fontMd
                color: Theme.inkFaint
            }

        }

        MouseArea {
            id: wpMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.openWallpapers();
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }

        }


        Specular {
            anchors.fill: parent
            radius: parent.radius
            mouse: wpMouse
        }
    }

}
