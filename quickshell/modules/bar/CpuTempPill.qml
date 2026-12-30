import "../../components"
import "../../theme"
import "../thermal"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// CPU temperature on the bar. The number is thermal-guard's own Tctl reading, taken
// from the Thermal singleton, so the bar shows the exact sensor the guard throttles
// on rather than a second, possibly disagreeing, read of the same file.
//
// Hovering opens a card with the load detail, pinned below the pill like the other
// bar cards: it does not follow the cursor and does not cover the pill's hit area.
Rectangle {
    id: root

    // Load detail, sampled here rather than in Thermal: that singleton is only the
    // guard's monitoring format, and this is a bar-local concern.
    property real load: 0
    property real load1: 0
    property real load5: 0
    property real load15: 0
    property int cores: 0
    property bool hovered: false
    // Rolling history for the pill sparkline and the card chart. The push lives
    // with the other signal updates so the graph and the number never disagree.
    property var history: []

    // Ambient thermal state. The guard doing its job is a system condition, not a
    // number you have to hover to discover, so ramping/floor tint the pill warm and
    // pulse it once on entry.
    readonly property bool guardActive: Thermal.ok && (Thermal.state === "ramping" || Thermal.state === "floor")
    readonly property color guardColor: Thermal.state === "floor" ? Theme.danger : Theme.warn
    // Drives the one-shot pulse; scale is a transform, so it never disturbs the bar
    // layout the way a width or margin animation would.
    property real pulse: 0

    // Previous /proc/stat totals, for the utilisation delta.
    property real prevTotal: 0
    property real prevIdle: 0

    // Comfortable, warm, and at the guard's target. Theme.danger is the palette's fixed
    // danger colour; the warm step has no token, so it uses the Catppuccin yellow the
    // rice already hard-codes elsewhere.
    readonly property real warnAt: 75
    readonly property real hotAt: 85
    readonly property color tempColor: {
        if (!Thermal.ok)
            return Theme.inkFaint;

        if (Thermal.tctl >= root.hotAt)
            return Theme.danger;

        if (Thermal.tctl >= root.warnAt)
            return Theme.warn;

        return Theme.ink;
    }

    function ingest(line) {
        const text = line.trim();
        if (text === "")
            return ;

        // Aggregate CPU line: "cpu user nice system idle iowait irq softirq steal ..."
        if (text.indexOf("cpu") === 0) {
            const f = text.split(/\s+/);
            let total = 0;
            for (let i = 1; i < f.length && i <= 8; i++)
                total += Number(f[i]) || 0;

            const idle = (Number(f[4]) || 0) + (Number(f[5]) || 0);
            // The first sample only establishes a baseline.
            if (root.prevTotal > 0 && total > root.prevTotal) {
                const dt = total - root.prevTotal;
                const di = idle - root.prevIdle;
                root.load = Math.max(0, Math.min(1, 1 - di / dt));
                root.pushHistory(root.load);
            }

            root.prevTotal = total;
            root.prevIdle = idle;
            return ;
        }

        // loadavg: "2.15 3.12 4.03 4/1821 207938"
        const parts = text.split(/\s+/);
        if (parts.length >= 3 && !isNaN(parseFloat(parts[0]))) {
            root.load1 = parseFloat(parts[0]);
            root.load5 = parseFloat(parts[1]);
            root.load15 = parseFloat(parts[2]);
        }
    }

    readonly property int historyLength: 36

    function pushHistory(value) {
        const v = Math.max(0, Math.min(1, Number(value) || 0));
        const next = root.history.length >= root.historyLength ? root.history.slice(1) : root.history.slice();
        next.push(v);
        root.history = next;
    }

    implicitHeight: 28
    implicitWidth: pillLayout.implicitWidth + 16
    radius: Theme.radiusSm
    color: pillMouse.containsMouse ? Theme.bodyMid : Theme.bodyLow
    border.color: pillMouse.containsMouse ? Theme.accent : (root.guardActive ? root.guardColor : Theme.bodyMid)
    border.width: Theme.borderWidth
    scale: 1 + root.pulse
    transformOrigin: Item.Center

    onGuardActiveChanged: {
        if (root.guardActive)
            pulseAnim.restart();

    }

    SequentialAnimation {
        id: pulseAnim

        NumberAnimation {
            target: root
            property: "pulse"
            to: 0.06
            duration: Theme.animFast
            easing.type: Theme.easeGeneral
        }

        NumberAnimation {
            target: root
            property: "pulse"
            to: 0
            duration: Theme.animSlow
            easing.type: Theme.easeGeneral
        }

    }

    // One loop for both numbers, so the bar keeps a single sampler process instead of
    // a timer per metric.
    Process {
        id: sampler

        running: true
        command: ["sh", "-c", "while :; do grep '^cpu ' /proc/stat; cat /proc/loadavg; sleep 1; done"]

        stdout: SplitParser {
            onRead: (line) => root.ingest(line)
        }

    }

    // Core count, once: load average only means something per core.
    Process {
        id: coresProc

        running: true
        command: ["nproc"]

        stdout: SplitParser {
            onRead: (line) => {
                const n = parseInt(line.trim(), 10);
                if (n > 0)
                    root.cores = n;

            }
        }

    }

    Specular {
        anchors.fill: parent
        radius: root.radius
        size: 70
        maxOpacity: 0.11
        active: pillMouse.containsMouse
        pointerX: pillMouse.mouseX
        pointerY: pillMouse.mouseY
    }

    RowLayout {
        id: pillLayout

        anchors.centerIn: parent
        spacing: 6

        Text {
            text: "󰔏"
            font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
            font.pixelSize: Theme.fontMd
            // The glyph carries the guard state; the number below carries the
            // temperature, so the two signals stay separable.
            color: !Thermal.ok ? Theme.inkFaint : (root.guardActive ? root.guardColor : root.tempColor)
        }

        Sparkline {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 12
            samples: root.history
            color: root.tempColor
            visible: root.history.length > 1
        }

        Text {
            text: Thermal.ok ? Math.round(Thermal.tctl) + "°C" : "—"
            font.family: "JetBrainsMono Nerd Font, sans-serif"
            font.pixelSize: Theme.fontSm
            color: Thermal.ok ? root.tempColor : Theme.inkFaint
        }

    }

    MouseArea {
        id: pillMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: root.hovered = true
        onExited: root.hovered = false
    }

    // Detail card, pinned a fixed distance under the pill.
    TooltipCard {
        id: cpuCard

        anchorItem: root
        // Grows leftwards from the pill's bottom-left so it stays on screen at the
        // right end of the bar.
        anchor.edges: Edges.Bottom | Edges.Left
        anchor.gravity: Edges.Bottom | Edges.Right
        shown: root.hovered

        Item {
            implicitWidth: 210
            implicitHeight: cardColumn.implicitHeight

            ColumnLayout {
                id: cardColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 8

                // Header: what this card is, and whether the guard is live.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "󰔏"
                        font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Thermal.ok ? root.tempColor : Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "CPU"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        font.bold: true
                        color: Theme.ink
                    }

                    Text {
                        text: Thermal.ok ? Thermal.state : "no sensor"
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: root.guardActive ? root.guardColor : Theme.inkFaint
                    }

                }

                // Load over the last minute, with the current load bar under it
                // so the number still reads at a glance.
                Sparkline {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    samples: root.history
                    color: Theme.accent
                    filled: true
                    visible: root.history.length > 1
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Theme.bodyMid

                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, root.load))
                        height: parent.height
                        radius: parent.radius
                        color: Theme.accent
                    }

                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 4

                    Text {
                        text: "Load"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: Math.round(root.load * 100) + "%"
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.ink
                    }

                    Text {
                        text: "Average"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.load1.toFixed(2) + "  " + root.load5.toFixed(2) + "  " + root.load15.toFixed(2)
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.ink
                    }

                    Text {
                        text: "Cores"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.cores > 0 ? String(root.cores) : "—"
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.ink
                    }

                    Text {
                        text: "Temp"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: Thermal.ok ? Thermal.tctl.toFixed(1) + " °C" : "—"
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Thermal.ok ? root.tempColor : Theme.inkFaint
                    }

                    Text {
                        text: "Guard"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        // Only meaningful once the guard reports a target.
                        text: Thermal.ok ? Thermal.target.toFixed(0) + " °C" : "—"
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.ink
                    }

                    Text {
                        text: "Ceiling"
                        font.family: "sans-serif"
                        font.pixelSize: Theme.fontSm
                        color: Theme.inkFaint
                    }

                    Text {
                        Layout.fillWidth: true
                        text: Thermal.ok ? Thermal.ceilingGhz.toFixed(2) + " / " + Thermal.maxGhz.toFixed(2) + " GHz" : "—"
                        horizontalAlignment: Text.AlignRight
                        font.family: "JetBrainsMono Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontSm
                        // A reduced ceiling is the guard doing its job, so it is worth
                        // seeing at a glance.
                        color: Thermal.throttled ? Theme.danger : Theme.ink
                    }

                }

            }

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

}
