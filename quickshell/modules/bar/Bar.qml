import "../../components"
import "../../theme"
import "../controlpanel"
import "../thermal"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland

PanelWindow {
    id: barRoot

    screen: {
        const mon = Hyprland.focusedMonitor;
        if (mon) {
            for (let i = 0; i < Quickshell.screens.length; i++) {
                if (Quickshell.screens[i].name === mon.name)
                    return Quickshell.screens[i];

            }
        }
        if (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.monitor) {
            const wsMonName = Hyprland.focusedWorkspace.monitor.name;
            for (let j = 0; j < Quickshell.screens.length; j++) {
                if (Quickshell.screens[j].name === wsMonName)
                    return Quickshell.screens[j];

            }
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }
    anchors.top: true
    anchors.left: true
    anchors.right: true
    margins.top: 8
    margins.left: 12
    margins.right: 12
    implicitHeight: 42
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top

    // Arrival: the bar settles in when the shell starts, left to right, and the
    // hairline draws itself across rather than appearing whole. One value drives
    // every group, each with its own slice of it, so the order is stated once here
    // instead of as three timers that can drift apart.
    property real revealT: 0

    // The arrival is done once revealT settles; after that the hairline switches
    // from drawing in to breathing.
    readonly property bool arrived: revealT >= 0.999
    // 0..1 slow sine, one breath per lap of Theme.hairPhase (about ten seconds).
    // The same clock the sheen rides, so the line moves as one system, and it
    // stops with the rest of the motion when Theme.motionScale is zero.
    readonly property real idleBreath: 0.5 - 0.5 * Math.cos(Theme.hairPhase * Math.PI * 2)

    // Media-aware hairline: while a player is playing, the two representative
    // colours from its album art wash over the bar hairline. Nothing runs when no
    // player is playing; the sample is one short python call per track change.
    readonly property var playingPlayer: {
        const list = Mpris.players.values || [];
        for (let i = 0; i < list.length; i++) {
            const p = list[i];
            if (p && p.isPlaying)
                return p;

        }
        return null;
    }
    readonly property string mediaArt: (barRoot.playingPlayer && barRoot.playingPlayer.trackArtUrl) ? String(barRoot.playingPlayer.trackArtUrl) : ""
    readonly property string artColorsScript: Quickshell.shellDir + "/scripts/art_colors.py"
    property color mediaColorA: "transparent"
    property color mediaColorB: "transparent"
    property bool mediaReady: false
    property string requestedArt: ""
    readonly property real mediaAmount: (barRoot.playingPlayer !== null && barRoot.mediaReady) ? 1 : 0

    function refreshMediaArt() {
        const art = barRoot.mediaArt;
        if (art === "") {
            barRoot.mediaReady = false;
            barRoot.requestedArt = "";
            return;
        }
        barRoot.requestedArt = art;
        artColorsProc.exec(["python3", barRoot.artColorsScript, art]);
    }

    onMediaArtChanged: barRoot.refreshMediaArt()
    Component.onCompleted: barRoot.refreshMediaArt()

    Process {
        id: artColorsProc

        stdout: StdioCollector {
            onStreamFinished: {
                if (barRoot.requestedArt === "" || barRoot.requestedArt !== barRoot.mediaArt)
                    return;

                const parts = this.text.trim().split(/\s+/);
                if (parts.length >= 2) {
                    barRoot.mediaColorA = parts[0];
                    barRoot.mediaColorB = parts[1];
                    barRoot.mediaReady = true;
                }
            }
        }

    }

    // A group's slice of the arrival: 0 until `start`, then eased to 1 over `span`.
    function slice(start, span) {
        return Math.max(0, Math.min(1, (revealT - start) / span));
    }

    NumberAnimation on revealT {
        from: 0
        to: 1
        duration: Math.round(620 * Theme.motionScale)
        easing.type: Theme.easeEntrance
        running: true
    }

    Rectangle {
        id: container

        anchors.fill: parent
        color: Theme.glass
        border.color: Theme.bodyMid
        border.width: Theme.borderWidth
        radius: Theme.radiusLg

        // Her hairline along the top edge of the bar. This is the one hairline
        // that is on screen the whole time: on a card the same line is 1px of
        // light you have to go looking for, and the drift is invisible because
        // the card is only open for a few seconds. On the bar it just runs.
        // The bar's hairline is the one living line on screen. It draws in on
        // arrival, then breathes while the desktop is idle and warms when the
        // thermal guard is working; this is not a decorative extra, the line
        // already exists and now carries a little state.
        HairBar {
            id: barHair

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: parent.radius
            anchors.rightMargin: parent.radius
            anchors.topMargin: 1
            height: 2
            radius: 0
            opacity: 0.55
            fadeTo: "end"
            progress: barRoot.revealT
            heatColor: Thermal.state === "floor" ? Theme.danger : Theme.warn
            heatAmount: {
                if (!Thermal.ok)
                    return 0;

                if (Thermal.state === "floor")
                    return 0.35 + 0.12 * barRoot.idleBreath;

                if (Thermal.state === "ramping")
                    return 0.22 + 0.08 * barRoot.idleBreath;

                return 0;
            }
            pulseOpacity: barRoot.arrived ? 0.055 + 0.035 * barRoot.idleBreath : 0
            mediaColorA: barRoot.mediaColorA
            mediaColorB: barRoot.mediaColorB
            mediaAmount: barRoot.mediaAmount
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 12

            // Left: LauncherButton + Workspaces
            RowLayout {
                id: leftGroup

                spacing: 8
                Layout.alignment: Qt.AlignVCenter
                opacity: barRoot.slice(0.00, 0.60)
                transform: Translate {
                    y: (1 - leftGroup.opacity) * 5
                }

                LauncherButton {
                }

                ClipboardButton {
                }

                Workspaces {
                }

            }

            // Center: Clock
            Clock {
                id: centerGroup

                opacity: barRoot.slice(0.12, 0.60)
                transform: Translate {
                    y: (1 - centerGroup.opacity) * 5
                }
            }

            // Right Module
            RowLayout {
                id: rightGroup

                spacing: 8
                Layout.alignment: Qt.AlignVCenter
                opacity: barRoot.slice(0.24, 0.60)
                transform: Translate {
                    y: (1 - rightGroup.opacity) * 5
                }

                CpuTempPill {
                }

                RamPill {
                }

                GpuPill {
                }

                BluetoothBatteryPill {
                }

                UsagePill {
                }

                Tray {
                }

                StatusPill {
                    id: statusPill

                    onClicked: {
                        controlPanel.toggle();
                    }
                }

                PowerButton {
                    active: controlPanel.shown && controlPanel.currentView === "power"
                    onClicked: controlPanel.togglePower()
                }

            }

        }

    }

    ControlPanel {
        id: controlPanel

        triggerItem: statusPill
    }

}
