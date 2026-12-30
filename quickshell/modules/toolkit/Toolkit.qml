import "../../components"
import "../../theme"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Toolkit: one-off jobs that do not need a whole app. The first one is Compress,
// which shrinks an image or a clip to a byte target -- Discord's 10 MB free
// upload limit by default -- and writes a .min copy beside the original.
//
// It is a small kit, not a settings page: Settings holds switches that change
// the shell, this holds actions you run and forget.
//
//   qs ipc call toolkit toggle      (bound to SUPER + K)
PanelWindow {
    id: root

    property bool shown: false
    readonly property bool onScreen: shown || card.opacity > 0.001

    // Entries from toolkit_scan.py: {path, name, size, kind, mtime}
    property var candidates: []
    property int selected: 0
    property real target: 10
    readonly property var targets: [10, 8, 5, 3]

    property bool scanning: false
    property bool busy: false
    property bool finished: false
    property bool resultOk: true
    property var logLines: []
    property string previewSource: ""
    property string previewPending: ""
    property string page: "compress"

    readonly property string compressScript: Quickshell.shellDir + "/scripts/compress.sh"
    readonly property string scanScript: Quickshell.shellDir + "/scripts/toolkit_scan.py"
    readonly property var current: (root.selected >= 0 && root.selected < root.candidates.length) ? root.candidates[root.selected] : null

    function sizeLabel(bytes) {
        if (!bytes || bytes <= 0)
            return "";

        if (bytes < 1000000)
            return Math.round(bytes / 1000) + " KB";

        return (bytes / 1000000).toFixed(1) + " MB";
    }

    function open() {
        root.shown = true;
        // Refresh only when there is nothing to show: a reopened panel should
        // keep the file you had selected instead of rescanning under your cursor.
        if (root.candidates.length === 0)
            root.refresh();
    }

    function close() {
        root.shown = false;
    }

    function toggle() {
        if (root.shown)
            root.close();
        else
            root.open();
    }

    function refresh() {
        if (root.busy || root.scanning)
            return;

        root.scanning = true;
        scanProc.exec(["python3", root.scanScript]);
    }

    // A rescan keeps the selected file selected even if its row moved.
    function reselect(path) {
        const i = root.candidates.findIndex(entry => entry.path === path);
        root.selected = i >= 0 ? i : 0;
    }

    function select(i) {
        if (i < 0 || i >= root.candidates.length)
            return;

        root.selected = i;
        root.finished = false;
        root.logLines = [];
        root.previewSource = "";
        const c = root.candidates[i];
        if (c.kind === "image") {
            root.previewSource = "file://" + c.path;
            return;
        }
        // Video gets one grabbed frame, so the row has something to show.
        const out = "/tmp/qs-toolkit-preview-" + Date.now() + ".png";
        root.previewPending = out;
        previewProc.exec(["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", c.path, "-vf", "scale=480:-2", "-frames:v", "1", out]);
    }

    function compressSelected() {
        const c = root.current;
        if (!c || root.busy)
            return;

        root.busy = true;
        root.finished = false;
        root.resultOk = true;
        root.logLines = [];
        root.previewPending = "";
        compressProc.exec(["bash", root.compressScript, "--target", String(root.target), c.path]);
    }

    function browse() {
        if (root.busy)
            return;

        browseProc.exec(["zenity", "--file-selection", "--title", "Choose media to compress", "--file-filter", "Media | *.jpg *.jpeg *.png *.webp *.bmp *.mp4 *.mkv *.mov *.webm *.avi *.m4v"]);
    }

    function addPicked(path) {
        const p = String(path).trim();
        if (p === "" || p.charAt(0) !== "/")
            return;

        const name = p.slice(p.lastIndexOf("/") + 1);
        const low = name.toLowerCase();
        let kind = "";
        if (/\.(jpg|jpeg|png|webp|bmp|tif|tiff)$/.test(low))
            kind = "image";
        else if (/\.(mp4|mkv|mov|webm|avi|m4v|ts)$/.test(low))
            kind = "video";
        if (kind === "")
            return;

        const next = root.candidates.filter(entry => entry.path !== p);
        next.unshift({ path: p, name: name, size: 0, kind: kind, mtime: 0 });
        root.candidates = next;
        root.select(0);
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    color: "transparent"
    visible: onScreen
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-toolkit"
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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

        target: "toolkit"
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.shown
        onActivated: root.close()
    }

    // ---- the jobs ---------------------------------------------------------
    Process {
        id: scanProc

        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try {
                    list = JSON.parse(this.text);
                } catch (e) {
                    list = [];
                }
                const wasSelected = root.current ? root.current.path : "";
                root.scanning = false;
                root.candidates = Array.isArray(list) ? list : [];
                if (root.candidates.length > 0) {
                    root.reselect(wasSelected);
                    root.select(root.selected);
                }
            }
        }

        onExited: root.scanning = false
    }

    Process {
        id: compressProc

        stdout: SplitParser {
            onRead: (line) => {
                const text = line.trim();
                if (text === "")
                    return;

                root.logLines = root.logLines.concat([text]).slice(-6);
            }
        }

        onExited: (exitCode) => {
            root.busy = false;
            root.finished = true;
            root.resultOk = exitCode === 0;
        }
    }

    Process {
        id: previewProc

        onExited: {
            if (root.previewPending !== "") {
                root.previewSource = "file://" + root.previewPending;
                root.previewPending = "";
            }
        }
    }

    Process {
        id: browseProc

        stdout: StdioCollector {
            onStreamFinished: root.addPicked(this.text)
        }
    }

    // ---- surface ----------------------------------------------------------
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Theme.edge.r, Theme.edge.g, Theme.edge.b, 0.5)
            opacity: root.shown ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: root.shown ? Theme.animNormal : Theme.animExit
                    easing.type: root.shown ? Theme.easeEntrance : Theme.easeExit
                }

            }

        }

    }

    Rectangle {
        id: card

        width: 720
        anchors.centerIn: parent
        implicitHeight: body.implicitHeight + 36
        color: Theme.bodyMid
        radius: Theme.radiusLg
        border.color: Theme.rim
        border.width: Theme.borderWidth
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : Theme.scaleDown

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

        HairBar {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: card.radius
            anchors.rightMargin: card.radius
            anchors.topMargin: 1
            height: 2
            radius: 0
            opacity: 0.34
            fadeTo: "end"
        }

        ScanReveal {
            anchors.fill: parent
            active: root.shown
            z: 100
        }

        // Absorb clicks so the backdrop does not close the panel from inside it.
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: body

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: "Toolkit"
                    color: Theme.ink
                    font.pixelSize: Theme.fontXl
                    font.bold: true
                }

                Item {
                    Layout.fillWidth: true
                }

                RowLayout {
                    spacing: 2

                    Rectangle {
                        id: compressTab

                        readonly property bool isActive: root.page === "compress"

                        implicitWidth: compressTabText.implicitWidth + 20
                        implicitHeight: 30
                        radius: Theme.radiusSm
                        color: compressTab.isActive ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14) : (compressTabMouse.containsMouse ? Theme.bodyTop : "transparent")

                        Text {
                            id: compressTabText

                            anchors.centerIn: parent
                            text: "COMPRESS"
                            color: compressTab.isActive ? Theme.accent : (compressTabMouse.containsMouse ? Theme.ink : Theme.inkFaint)
                            font.family: "monospace"
                            font.pixelSize: Theme.fontSm
                            font.letterSpacing: 1.2
                        }

                        MouseArea {
                            id: compressTabMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.page = "compress"
                        }

                    }

                    Rectangle {
                        id: devTab

                        readonly property bool isActive: root.page === "dev"

                        implicitWidth: devTabText.implicitWidth + 20
                        implicitHeight: 30
                        radius: Theme.radiusSm
                        color: devTab.isActive ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14) : (devTabMouse.containsMouse ? Theme.bodyTop : "transparent")

                        Text {
                            id: devTabText

                            anchors.centerIn: parent
                            text: "DEV TOOLS"
                            color: devTab.isActive ? Theme.accent : (devTabMouse.containsMouse ? Theme.ink : Theme.inkFaint)
                            font.family: "monospace"
                            font.pixelSize: Theme.fontSm
                            font.letterSpacing: 1.2
                        }

                        MouseArea {
                            id: devTabMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.page = "dev"
                        }

                    }

                }

            }

            HairBar {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                height: 1
                radius: 0
                opacity: 0.5
                fadeTo: "end"
                visible: root.page === "compress"
            }

            // Height follows the taller column rather than being pinned: the
            // right column grows a log card when a job runs, and a fixed row
            // height made it paint past the bottom of the window.
            RowLayout {
                Layout.fillWidth: true
                visible: root.page === "compress"
                spacing: 16

                // Left: the files waiting to be compressed. Pinned to the top:
                // a layout's implicit maximum is its children's, so capping the
                // list below made this column shorter than the row and the row
                // centred it against the taller right column.
                ColumnLayout {
                    Layout.preferredWidth: 300
                    Layout.alignment: Qt.AlignTop
                    spacing: 6

                    Text {
                        text: root.candidates.length > 0 ? root.candidates.length + " file" + (root.candidates.length === 1 ? "" : "s") + " found" : (root.scanning ? "Scanning…" : "Nothing found")
                        color: Theme.inkFaint
                        font.pixelSize: Theme.fontSm
                    }

                    ListView {
                        id: fileList

                        Layout.fillWidth: true
                        // A stable floor so the left column keeps its shape when
                        // the right column grows a log.
                        Layout.preferredHeight: 236
                        visible: root.candidates.length > 0
                        clip: true
                        spacing: 4
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.candidates

                        delegate: Rectangle {
                            id: rowItem

                            required property var modelData
                            required property int index
                            readonly property bool isSelected: index === root.selected

                            width: ListView.view ? ListView.view.width : 0
                            height: 44
                            radius: Theme.radiusSm
                            color: rowItem.isSelected ? Theme.bodyTop : (rowMouse.containsMouse ? Theme.bodyMid : Theme.bodyLow)
                            border.color: rowItem.isSelected ? Theme.accent : "transparent"
                            border.width: Theme.borderWidth

                            MouseArea {
                                id: rowMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.select(rowItem.index)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Text {
                                    text: rowItem.modelData.kind === "video" ? "󰕧" : "󰋩"
                                    font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                                    font.pixelSize: Theme.fontLg
                                    color: rowItem.isSelected ? Theme.accent : Theme.inkFaint
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: rowItem.modelData.name
                                    color: Theme.ink
                                    font.pixelSize: Theme.fontSm
                                    elide: Text.ElideMiddle
                                }

                                Text {
                                    text: root.sizeLabel(rowItem.modelData.size)
                                    color: Theme.inkFaint
                                    font.family: "monospace"
                                    font.pixelSize: Theme.fontSm
                                }

                            }

                        }

                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.candidates.length === 0
                        text: root.scanning ? "Looking in Downloads, Screenshots and screencap…" : "Drop a picture or clip into Downloads, Pictures/Screenshots or Videos/screencap, or use Browse."
                        color: Theme.inkFaint
                        font.pixelSize: Theme.fontSm
                        wrapMode: Text.WordWrap
                    }

                }

                // Right: what happens to the selected file.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 170
                        radius: Theme.radiusSm
                        color: Theme.bodyLow
                        border.color: Theme.rim
                        border.width: Theme.borderWidth
                        clip: true

                        Image {
                            anchors.fill: parent
                            anchors.margins: 6
                            source: root.previewSource
                            visible: source !== ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: root.previewSource === ""
                            text: root.current ? (root.current.kind === "video" ? "Grabbing a frame…" : "No preview") : "Pick a file"
                            color: Theme.inkFaint
                            font.pixelSize: Theme.fontSm
                        }

                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.current ? root.current.name : "No file selected"
                        color: Theme.ink
                        font.pixelSize: Theme.fontMd
                        font.bold: true
                        elide: Text.ElideMiddle
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.current ? root.sizeLabel(root.current.size) + " · " + root.current.kind : ""
                        color: Theme.inkFaint
                        font.pixelSize: Theme.fontSm
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "Target"
                            color: Theme.ink
                            font.pixelSize: Theme.fontMd
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: root.targets

                            delegate: Rectangle {
                                id: targetChip

                                required property var modelData
                                readonly property bool isActive: root.target === modelData

                                implicitWidth: targetText.implicitWidth + 18
                                implicitHeight: 24
                                radius: Theme.radiusSm
                                color: targetChip.isActive ? Theme.accent : (targetMouse.containsMouse ? Theme.bodyTop : Theme.bodyLow)
                                border.color: targetChip.isActive ? Theme.accent : Theme.rim
                                border.width: Theme.borderWidth

                                Text {
                                    id: targetText

                                    anchors.centerIn: parent
                                    text: targetChip.modelData + " MB"
                                    font.pixelSize: Theme.fontSm
                                    font.family: "monospace"
                                    color: targetChip.isActive ? Theme.glass : Theme.inkFaint
                                }

                                MouseArea {
                                    id: targetMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.target = targetChip.modelData
                                }

                            }

                        }

                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        // Primary action
                        Rectangle {
                            id: compressButton

                            implicitWidth: compressLabel.implicitWidth + 28
                            implicitHeight: 32
                            radius: Theme.radiusSm
                            color: (!root.current || root.busy) ? Theme.bodyLow : (compressMouse.containsMouse ? Theme.accentCyan : Theme.accent)
                            border.color: (!root.current || root.busy) ? Theme.rim : "transparent"
                            border.width: Theme.borderWidth
                            opacity: (!root.current || root.busy) ? 0.6 : 1

                            Text {
                                id: compressLabel

                                anchors.centerIn: parent
                                text: root.busy ? "Working…" : "Compress"
                                font.pixelSize: Theme.fontMd
                                font.bold: true
                                color: (!root.current || root.busy) ? Theme.inkFaint : Theme.glass
                            }

                            MouseArea {
                                id: compressMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.compressSelected()
                            }

                        }

                        Rectangle {
                            id: browseButton

                            implicitWidth: browseLabel.implicitWidth + 24
                            implicitHeight: 32
                            radius: Theme.radiusSm
                            color: browseMouse.containsMouse ? Theme.bodyTop : Theme.bodyLow
                            border.color: Theme.rim
                            border.width: Theme.borderWidth

                            Text {
                                id: browseLabel

                                anchors.centerIn: parent
                                text: "Browse…"
                                font.pixelSize: Theme.fontMd
                                color: Theme.ink
                            }

                            MouseArea {
                                id: browseMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.browse()
                            }

                        }

                        Rectangle {
                            id: refreshButton

                            implicitWidth: refreshLabel.implicitWidth + 24
                            implicitHeight: 32
                            radius: Theme.radiusSm
                            color: refreshMouse.containsMouse ? Theme.bodyTop : Theme.bodyLow
                            border.color: Theme.rim
                            border.width: Theme.borderWidth

                            Text {
                                id: refreshLabel

                                anchors.centerIn: parent
                                text: root.scanning ? "Scanning…" : "Refresh"
                                font.pixelSize: Theme.fontMd
                                color: Theme.ink
                            }

                            MouseArea {
                                id: refreshMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.refresh()
                            }

                        }

                    }

                    // The job's own account of itself: the script's lines, last one
                    // tinted by whether the run succeeded.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.logLines.length > 0
                        implicitHeight: logColumn.implicitHeight + 16
                        radius: Theme.radiusSm
                        color: Theme.bodyLow
                        border.color: Theme.rim
                        border.width: Theme.borderWidth

                        ColumnLayout {
                            id: logColumn

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 2

                            Repeater {
                                model: root.logLines

                                delegate: Text {
                                    required property var modelData
                                    required property int index
                                    readonly property bool isLast: index === root.logLines.length - 1

                                    Layout.fillWidth: true
                                    text: modelData
                                    font.family: "monospace"
                                    font.pixelSize: Theme.fontSm
                                    elide: Text.ElideRight
                                    color: (root.finished && isLast) ? (root.resultOk ? Theme.success : Theme.danger) : Theme.inkFaint
                                }

                            }

                        }

                    }

                }

            }

            DevTools {
                id: devTools

                visible: root.page === "dev"
                Layout.fillWidth: true
            }

        }

    }

}