import "../../theme"
import QtQuick
import QtQuick.Layouts
import "../../components"
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris

// Click-through panel for the bar clock: month calendar plus whatever is playing.
// The clock was the only bar module with no click target, so this completes the bar's
// interaction grammar without adding a second place to look for time.
PopupWindow {
    id: root

    property Item anchorItem
    property bool shown: false
    // A plain `date` re-evaluates the "today" highlight when the day rolls over.
    property date today: new Date()
    property int viewYear: root.today.getFullYear()
    property int viewMonth: root.today.getMonth()
    property bool analyticsShown: false
    property string selectedAnalyticsDay: ""
    property var analytics: ({})
    property string analyticsError: ""
    property bool analyticsLoading: false

    readonly property var player: Mpris.players.values.length > 0 ? Mpris.players.values[0] : null
    readonly property bool hasTrack: root.player !== null && (root.player.trackTitle || "") !== ""

    function open() {
        root.viewYear = root.today.getFullYear();
        root.viewMonth = root.today.getMonth();
        root.shown = true;
    }

    function close() {
        if (root.shown)
            root.shown = false;

    }

    function toggle() {
        if (root.shown)
            root.close();
        else
            root.open();
    }

    function shiftMonth(delta) {
        let m = root.viewMonth + delta;
        let y = root.viewYear;
        if (m < 0) {
            m = 11;
            y -= 1;
        } else if (m > 11) {
            m = 0;
            y += 1;
        }
        root.viewMonth = m;
        root.viewYear = y;
        root.selectedAnalyticsDay = "";
        if (root.analyticsShown)
            root.refreshAnalytics(false);
    }

    function analyticsMonth() {
        return root.viewYear + "-" + String(root.viewMonth + 1).padStart(2, "0");
    }

    function refreshAnalytics(force) {
        if (root.analyticsLoading)
            return;
        root.analyticsLoading = true;
        analyticsProc.exec([Quickshell.env("HOME") + "/.config/quickshell/scripts/inferhub_analytics.py", root.analyticsMonth(), force ? "refresh" : "status"]);
    }

    function amount(value) {
        return "$" + Number(value || 0).toFixed(4);
    }

    readonly property var selectedDay: root.selectedAnalyticsDay && root.analytics.days ? root.analytics.days[root.selectedAnalyticsDay] : null
    readonly property var selectedModels: {
        if (!root.selectedDay)
            return [];
        const models = Object.keys(root.selectedDay.models || {}).map(name => {
            const model = root.selectedDay.models[name];
            return { name: name, earnings: model.earnings, requests: model.requests, tokens: model.tokens };
        });
        models.sort((a, b) => b.earnings - a.earnings);
        return models;
    }
    readonly property real maxDailyEarnings: {
        let largest = 0;
        for (const day of Object.values(root.analytics.days || {}))
            largest = Math.max(largest, Number(day.earnings || 0));
        return largest;
    }

    // Monday-first offset: JS getDay() is Sunday-based.
    function firstWeekdayMon(y, m) {
        return (new Date(y, m, 1).getDay() + 6) % 7;
    }

    function daysInMonth(y, m) {
        return new Date(y, m + 1, 0).getDate();
    }

    // Leading zeros stand in for the blank cells before day 1; trailing zeros pad the
    // last week so the grid stays rectangular.
    readonly property var cells: {
        const y = root.viewYear;
        const m = root.viewMonth;
        const lead = root.firstWeekdayMon(y, m);
        const total = root.daysInMonth(y, m);
        const out = [];
        for (let i = 0; i < lead; i++)
            out.push(0);

        for (let d = 1; d <= total; d++)
            out.push(d);

        while (out.length % 7 !== 0)
            out.push(0);

        return out;
    }

    readonly property int cellWidth: 34
    readonly property int cellHeight: 30

    anchor.item: anchorItem
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    // Negative bottom margin pushes the card below the item rather than moving the
    // anchor rect's top edge, matching TooltipCard.
    anchor.margins.bottom: -10
    color: "transparent"
    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight
    visible: root.shown || card.opacity > 0.001

    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.today = new Date()
    }

    Process {
        id: analyticsProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.analyticsLoading = false;
                try {
                    const result = JSON.parse(this.text.trim());
                    root.analyticsError = result.error || "";
                    if (!result.error)
                        root.analytics = result;
                } catch (e) {
                    root.analyticsError = "Could not read analytics response";
                }
            }
        }
    }

    HyprlandFocusGrab {
        active: root.backingWindowVisible && root.shown
        windows: [root]
        onCleared: root.close()
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.shown
        onActivated: root.close()
    }

    IpcHandler {
        function toggle() {
            root.toggle();
        }

        function open() {
            root.open();
        }

        function close() {
            root.close();
        }

        target: "clock"
    }

    // The scan, over the card. Placed as a sibling rather than inside GlassCard,
    // whose default property routes children into its ColumnLayout.
    ScanReveal {
        anchors.fill: parent
        active: root.shown
        z: 100
    }

    GlassCard {
        id: card

        // Width is fixed so the calendar grid keeps its rhythm; the height comes from
        // GlassCard's own content binding.
        implicitWidth: 292
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : Theme.scaleDown
        transformOrigin: Item.Top

        Behavior on opacity {
            NumberAnimation {
                duration: root.shown ? Theme.animNormal : Theme.animExit
                easing.type: root.shown ? Theme.easeEntrance : Theme.easeExit
            }

        }

        Behavior on scale {
            NumberAnimation {
                duration: root.shown ? Theme.animNormal : Theme.animExit
                easing.type: root.shown ? Theme.easeEntrance : Theme.easeExit
            }

        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Rectangle {
                implicitWidth: 22
                implicitHeight: 22
                radius: 11
                color: prevMouse.containsMouse ? Theme.bodyMid : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅁"
                    font.family: "MesloLGS Nerd Font"
                    font.pixelSize: 12
                    color: Theme.inkFaint
                }

                MouseArea {
                    id: prevMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(-1)
                }

            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Qt.formatDate(new Date(root.viewYear, root.viewMonth, 1), "MMMM yyyy")
                color: Theme.ink
                font.family: "Inter"
                font.pixelSize: Theme.fontMd
                font.bold: true
            }

            Rectangle {
                implicitWidth: 22
                implicitHeight: 22
                radius: 11
                color: nextMouse.containsMouse ? Theme.bodyMid : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅂"
                    font.family: "MesloLGS Nerd Font"
                    font.pixelSize: 12
                    color: Theme.inkFaint
                }

                MouseArea {
                    id: nextMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(1)
                }

            }

        }

        Grid {
            Layout.alignment: Qt.AlignHCenter
            columns: 7
            spacing: 2

            Repeater {
                model: ["M", "T", "W", "T", "F", "S", "S"]

                delegate: Text {
                    width: root.cellWidth
                    height: 16
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData
                    color: Theme.bodyTop
                    font.family: "Inter"
                    font.pixelSize: 10
                    font.bold: true
                }

            }

        }

        Grid {
            Layout.alignment: Qt.AlignHCenter
            columns: 7
            spacing: 2

            Repeater {
                model: root.cells

                delegate: Item {
                    width: root.cellWidth
                    height: root.cellHeight

                    readonly property bool isToday: modelData > 0 && root.viewYear === root.today.getFullYear() && root.viewMonth === root.today.getMonth() && modelData === root.today.getDate()

                    Rectangle {
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        radius: 13
                        color: parent.isToday ? Theme.accent : "transparent"
                    }

                    Text {
                        anchors.centerIn: parent
                        text: modelData > 0 ? modelData : ""
                        color: parent.isToday ? Theme.glass : Theme.inkFaint
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.bold: parent.isToday
                    }

                }

            }

        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.bodyMid
            visible: root.hasTrack || root.analyticsShown
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            visible: root.hasTrack

            Rectangle {
                implicitWidth: 34
                implicitHeight: 34
                radius: Theme.radiusSm
                color: Theme.glass
                clip: true

                Image {
                    anchors.fill: parent
                    source: (root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: source != ""
                }

            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    Layout.fillWidth: true
                    text: root.player ? (root.player.trackTitle || "") : ""
                    color: Theme.ink
                    font.family: "Inter"
                    font.pixelSize: Theme.fontSm
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    text: root.player ? (root.player.trackArtist || root.player.identity || "") : ""
                    color: Theme.inkFaint
                    font.family: "Inter"
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

            }

            RowLayout {
                spacing: 2

                Text {
                    text: "󰒮"
                    font.family: "MesloLGS Nerd Font"
                    font.pixelSize: 13
                    color: prevTrackMouse.containsMouse ? Theme.accent : Theme.inkFaint

                    MouseArea {
                        id: prevTrackMouse

                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.player)
                                root.player.previous();

                        }
                    }

                }

                Text {
                    text: (root.player && root.player.isPlaying) ? "󰏤" : "󰐊"
                    font.family: "MesloLGS Nerd Font"
                    font.pixelSize: 14
                    color: playMouse.containsMouse ? Theme.accent : Theme.ink

                    MouseArea {
                        id: playMouse

                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.player)
                                root.player.togglePlaying();

                        }
                    }

                }

                Text {
                    text: "󰒭"
                    font.family: "MesloLGS Nerd Font"
                    font.pixelSize: 13
                    color: nextTrackMouse.containsMouse ? Theme.accent : Theme.inkFaint

                    MouseArea {
                        id: nextTrackMouse

                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.player)
                                root.player.next();

                        }
                    }

                }

            }

        }

        Text {
            Layout.fillWidth: true
            visible: !root.hasTrack
            text: "Nothing playing"
            color: Theme.bodyTop
            font.family: "Inter"
            font.pixelSize: 10
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.bodyMid
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "InferHub analytics"
                color: Theme.inkDim
                font.family: "Inter"
                font.pixelSize: Theme.fontSm
                font.bold: true
            }

            Text {
                text: root.analyticsLoading ? "◌" : "↻"
                color: refreshAnalyticsMouse.containsMouse ? Theme.accentCyan : Theme.inkFaint
                font.pixelSize: Theme.fontMd
                MouseArea {
                    id: refreshAnalyticsMouse
                    anchors.fill: parent
                    anchors.margins: -5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.refreshAnalytics(true)
                }
            }

            Text {
                text: root.analyticsShown ? "⌃" : "⌄"
                color: toggleAnalyticsMouse.containsMouse ? Theme.ink : Theme.inkFaint
                font.pixelSize: Theme.fontMd
                MouseArea {
                    id: toggleAnalyticsMouse
                    anchors.fill: parent
                    anchors.margins: -5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.analyticsShown = !root.analyticsShown;
                        if (root.analyticsShown)
                            root.refreshAnalytics(false);
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7
            visible: root.analyticsShown

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: "Publisher earnings · " + Qt.formatDate(new Date(root.viewYear, root.viewMonth, 1), "MMMM")
                    color: Theme.inkFaint
                    font.family: "Inter"
                    font.pixelSize: 10
                }
                Text {
                    text: root.amount(Object.values(root.analytics.days || {}).reduce((sum, day) => sum + Number(day.earnings || 0), 0))
                    color: Theme.accentCyan
                    font.family: "JetBrainsMono Nerd Font, monospace"
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            Grid {
                Layout.alignment: Qt.AlignHCenter
                columns: 7
                spacing: 2
                Repeater {
                    model: root.cells
                    delegate: Item {
                        width: root.cellWidth
                        height: 31
                        readonly property string dayKey: modelData > 0 ? root.analyticsMonth() + "-" + String(modelData).padStart(2, "0") : ""
                        readonly property var dayStats: dayKey && root.analytics.days ? root.analytics.days[dayKey] : null
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            width: 16
                            height: parent.dayStats && root.maxDailyEarnings > 0 ? Math.max(2, 15 * Number(parent.dayStats.earnings) / root.maxDailyEarnings) : 2
                            radius: 2
                            color: root.selectedAnalyticsDay === parent.dayKey ? Theme.accentCyan : (parent.dayStats ? Theme.accent : Theme.bodyTop)
                        }
                        Text {
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData > 0 ? modelData : ""
                            color: root.selectedAnalyticsDay === parent.dayKey ? Theme.ink : Theme.inkFaint
                            font.family: "Inter"
                            font.pixelSize: 9
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: !!parent.dayStats
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.selectedAnalyticsDay = parent.dayKey
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: !!root.analyticsError
                text: root.analyticsError
                color: Theme.warn
                wrapMode: Text.Wrap
                font.family: "Inter"
                font.pixelSize: 10
            }

            Text {
                Layout.fillWidth: true
                visible: !root.analyticsError && !root.analyticsLoading && Object.keys(root.analytics.days || {}).length === 0
                text: "No publisher earnings recorded this month"
                color: Theme.inkFaint
                font.family: "Inter"
                font.pixelSize: 10
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !!root.selectedDay
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: root.selectedAnalyticsDay + "  ·  " + root.amount(root.selectedDay ? root.selectedDay.earnings : 0)
                        + "  ·  " + (root.selectedDay ? root.selectedDay.requests : 0) + " earning entries"
                    color: Theme.inkDim
                    font.family: "JetBrainsMono Nerd Font, monospace"
                    font.pixelSize: 10
                }
                Repeater {
                    model: root.selectedModels
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            text: modelData.name + "  ·  " + modelData.requests + " entries"
                            color: Theme.inkFaint
                            font.family: "Inter"
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                        Text {
                            text: root.amount(modelData.earnings)
                            color: Theme.accentCyan
                            font.family: "JetBrainsMono Nerd Font, monospace"
                            font.pixelSize: 9
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: (root.analytics.providers || []).length > 0
                text: {
                    const providers = root.analytics.providers || [];
                    const enabled = providers.filter(provider => provider.enabled).length;
                    const models = providers.reduce((sum, provider) => sum + Number(provider.enabledModelCount || 0), 0);
                    return "Providers  " + enabled + "/" + providers.length + " active  ·  " + models + " model offers"
                        + "\nMonthly model activity comes from earnings entries; provider model counts are current inventory."
                }
                color: Theme.inkFaint
                wrapMode: Text.Wrap
                font.family: "Inter"
                font.pixelSize: 9
            }

            Text {
                Layout.fillWidth: true
                visible: (root.analytics.models || []).length > 0
                text: "Provider ask counters are currently zero; monthly activity is counted from earnings ledger entries."
                color: Theme.warn
                wrapMode: Text.Wrap
                font.family: "Inter"
                font.pixelSize: 9
            }

            Repeater {
                model: (root.analytics.models || []).slice(0, 4)
                delegate: RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: modelData.id
                        color: Theme.inkFaint
                        font.family: "Inter"
                        font.pixelSize: 9
                        elide: Text.ElideRight
                    }
                    Text {
                        text: modelData.requests + " all-time req · " + Number(modelData.providers) + " prov"
                        color: Theme.inkDim
                        font.family: "JetBrainsMono Nerd Font, monospace"
                        font.pixelSize: 9
                    }
                }
            }
        }
    }

}
