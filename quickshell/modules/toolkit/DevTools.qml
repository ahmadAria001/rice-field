import "../../theme"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Dev tools: small, stateless text transformations. The tool registry drives the
// list and the action buttons; every operation is one entry in the op table and
// one pure JS helper, so the layout has no per-tool branches.
ColumnLayout {
    id: root

    property string tool: "base64"
    property string output: ""
    property bool outputError: false
    property bool copied: false
    property string pendingCopy: ""
    property real paneOpacity: 1

    readonly property var tools: [
        {
            id: "base64",
            label: "Base64",
            glyph: "󰘦",
            hint: "UTF-8 safe text and Base64 conversion.",
            input1: "Text or Base64",
            input2: "",
            inputs: 1,
            actions: [
                { label: "Encode", op: "base64-encode" },
                { label: "Decode", op: "base64-decode" }
            ]
        },
        {
            id: "json",
            label: "JSON",
            glyph: "󰅩",
            hint: "Format or minify JSON.",
            input1: "JSON",
            input2: "",
            inputs: 1,
            actions: [
                { label: "Format", op: "json-format" },
                { label: "Minify", op: "json-minify" }
            ]
        },
        {
            id: "url",
            label: "URL",
            glyph: "󰌹",
            hint: "Encode or decode a URL component.",
            input1: "Text or encoded URL component",
            input2: "",
            inputs: 1,
            actions: [
                { label: "Encode", op: "url-encode" },
                { label: "Decode", op: "url-decode" }
            ]
        },
        {
            id: "uuid",
            label: "UUID",
            glyph: "󰈷",
            hint: "Generate a RFC 4122 version 4 UUID.",
            input1: "",
            input2: "",
            inputs: 0,
            actions: [
                { label: "Generate", op: "uuid-v4" }
            ]
        },
        {
            id: "unix",
            label: "Unix time",
            glyph: "󰅐",
            hint: "Epoch seconds or milliseconds to a date, a date to epoch, or Now.",
            input1: "Timestamp or date",
            input2: "",
            inputs: 1,
            actions: [
                { label: "To date", op: "unix-to-date" },
                { label: "From date", op: "date-to-unix" },
                { label: "Now", op: "unix-now" }
            ]
        },
        {
            id: "colour",
            label: "Colour",
            glyph: "󰏘",
            hint: "Convert a hex colour or rgb() to hex, rgb and hsl.",
            input1: "Hex or rgb()",
            input2: "",
            inputs: 1,
            actions: [
                { label: "Convert", op: "colour-convert" }
            ]
        },
        {
            id: "regex",
            label: "Regex",
            glyph: "󰑑",
            hint: "Pattern in the first box, test text in the second. Wrap the pattern in /slashes/ to add flags.",
            input1: "Pattern",
            input2: "Test text",
            inputs: 2,
            actions: [
                { label: "Test", op: "regex-test" }
            ]
        },
        {
            id: "diff",
            label: "Diff",
            glyph: "󰢪",
            hint: "Line diff from the first text to the second.",
            input1: "Original",
            input2: "Changed",
            inputs: 2,
            actions: [
                { label: "Compare", op: "diff-lines" }
            ]
        }
    ]

    readonly property var currentTool: {
        for (let i = 0; i < root.tools.length; i++) {
            if (root.tools[i].id === root.tool)
                return root.tools[i];
        }
        return root.tools[0];
    }

    readonly property var opTable: ({
        "base64-encode": function (a) { return root.base64Encode(a); },
        "base64-decode": function (a) { return root.base64Decode(a); },
        "json-format": function (a) { return root.jsonFormat(a); },
        "json-minify": function (a) { return root.jsonMinify(a); },
        "url-encode": function (a) { return root.urlEncode(a); },
        "url-decode": function (a) { return root.urlDecode(a); },
        "uuid-v4": function () { return root.uuidV4(); },
        "unix-to-date": function (a) { return root.unixToDate(a); },
        "date-to-unix": function (a) { return root.dateToUnix(a); },
        "unix-now": function () { return root.unixNow(); },
        "colour-convert": function (a) { return root.colourConvert(a); },
        "regex-test": function (a, b) { return root.regexTest(a, b); },
        "diff-lines": function (a, b) { return root.diffLines(a, b); }
    })

    spacing: 10
    Layout.fillWidth: true

    // ---- operations -------------------------------------------------------

    function applyOp(op, a, b) {
        const fn = root.opTable[op];
        if (!fn)
            throw new Error("Unknown operation: " + op);
        return fn(a, b);
    }

    function run(op) {
        let result;
        try {
            result = root.applyOp(op, inputA.text, inputB.text);
        } catch (e) {
            root.output = "Error: " + (e && e.message ? e.message : String(e));
            root.outputError = true;
            return;
        }
        root.output = String(result);
        root.outputError = false;
    }

    function clearOutput() {
        root.output = "";
        root.outputError = false;
    }

    function selectTool(id) {
        root.tool = id;
        inputA.text = "";
        inputB.text = "";
        root.copied = false;
        root.clearOutput();
        paneFade.restart();
    }

    function copyOutput() {
        if (root.output === "")
            return;
        root.pendingCopy = root.output;
        copyProc.stdinEnabled = true;
        copyProc.exec(["wl-copy"]);
        root.copied = true;
        copyTimer.restart();
    }

    function utf8Bytes(str) {
        const bytes = [];
        const text = String(str);
        for (let i = 0; i < text.length; i++) {
            let code = text.charCodeAt(i);
            if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
                const low = text.charCodeAt(i + 1);
                if (low >= 0xDC00 && low <= 0xDFFF) {
                    code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                    i++;
                }
            }
            if (code < 0x80) {
                bytes.push(code);
            } else if (code < 0x800) {
                bytes.push(0xC0 | (code >> 6));
                bytes.push(0x80 | (code & 0x3F));
            } else if (code < 0x10000) {
                bytes.push(0xE0 | (code >> 12));
                bytes.push(0x80 | ((code >> 6) & 0x3F));
                bytes.push(0x80 | (code & 0x3F));
            } else {
                bytes.push(0xF0 | (code >> 18));
                bytes.push(0x80 | ((code >> 12) & 0x3F));
                bytes.push(0x80 | ((code >> 6) & 0x3F));
                bytes.push(0x80 | (code & 0x3F));
            }
        }
        return bytes;
    }

    function decodeUtf8(bytes) {
        let out = "";
        let i = 0;
        while (i < bytes.length) {
            const b0 = bytes[i++];
            if (b0 < 0x80) {
                out += String.fromCharCode(b0);
                continue;
            }
            let needed = 0;
            let code = 0;
            let min = 0;
            if ((b0 & 0xE0) === 0xC0) {
                needed = 1;
                code = b0 & 0x1F;
                min = 0x80;
            } else if ((b0 & 0xF0) === 0xE0) {
                needed = 2;
                code = b0 & 0x0F;
                min = 0x800;
            } else if ((b0 & 0xF8) === 0xF0) {
                needed = 3;
                code = b0 & 0x07;
                min = 0x10000;
            } else {
                throw new Error("Invalid Base64");
            }
            if (i + needed > bytes.length)
                throw new Error("Invalid Base64");
            for (let j = 0; j < needed; j++) {
                const b = bytes[i++];
                if ((b & 0xC0) !== 0x80)
                    throw new Error("Invalid Base64");
                code = (code << 6) | (b & 0x3F);
            }
            if (code < min || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF))
                throw new Error("Invalid Base64");
            if (code <= 0xFFFF) {
                out += String.fromCharCode(code);
            } else {
                code -= 0x10000;
                out += String.fromCharCode(0xD800 + (code >> 10));
                out += String.fromCharCode(0xDC00 + (code & 0x3FF));
            }
        }
        return out;
    }

    function base64Encode(a) {
        const bytes = root.utf8Bytes(a);
        const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        let out = "";
        for (let i = 0; i < bytes.length; i += 3) {
            const b0 = bytes[i];
            const has1 = i + 1 < bytes.length;
            const has2 = i + 2 < bytes.length;
            const b1 = has1 ? bytes[i + 1] : 0;
            const b2 = has2 ? bytes[i + 2] : 0;
            out += alphabet.charAt(b0 >> 2);
            out += alphabet.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
            out += has1 ? alphabet.charAt(((b1 & 0x0F) << 2) | (b2 >> 6)) : "=";
            out += has2 ? alphabet.charAt(b2 & 0x3F) : "=";
        }
        return out;
    }

    function base64Decode(a) {
        const cleaned = String(a).replace(/\s+/g, "");
        if (cleaned === "")
            return "";
        if (!/^[A-Za-z0-9+/]+={0,2}$/.test(cleaned) || cleaned.length % 4 !== 0)
            throw new Error("Invalid Base64");
        const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        const bytes = [];
        for (let i = 0; i < cleaned.length; i += 4) {
            const c0 = alphabet.indexOf(cleaned.charAt(i));
            const c1 = alphabet.indexOf(cleaned.charAt(i + 1));
            const ch2 = cleaned.charAt(i + 2);
            const ch3 = cleaned.charAt(i + 3);
            const c2 = ch2 === "=" ? 0 : alphabet.indexOf(ch2);
            const c3 = ch3 === "=" ? 0 : alphabet.indexOf(ch3);
            if (c0 < 0 || c1 < 0 || c2 < 0 || c3 < 0)
                throw new Error("Invalid Base64");
            if (ch2 === "=" && ch3 !== "=")
                throw new Error("Invalid Base64");
            const v = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
            bytes.push((v >> 16) & 0xFF);
            if (ch2 !== "=")
                bytes.push((v >> 8) & 0xFF);
            if (ch3 !== "=")
                bytes.push(v & 0xFF);
        }
        return root.decodeUtf8(bytes);
    }

    function parseJson(a) {
        try {
            return JSON.parse(a);
        } catch (e) {
            throw new Error("Invalid JSON: " + e.message);
        }
    }

    function jsonFormat(a) {
        return JSON.stringify(root.parseJson(a), null, 2);
    }

    function jsonMinify(a) {
        return JSON.stringify(root.parseJson(a));
    }

    function urlEncode(a) {
        return encodeURIComponent(a);
    }

    function urlDecode(a) {
        try {
            return decodeURIComponent(a);
        } catch (e) {
            throw new Error("Invalid URL encoding: " + e.message);
        }
    }

    function uuidV4() {
        const hex = "0123456789abcdef";
        const chars = [];
        for (let i = 0; i < 36; i++) {
            if (i === 8 || i === 13 || i === 18 || i === 23)
                chars.push("-");
            else if (i === 14)
                chars.push("4");
            else if (i === 19)
                chars.push(hex.charAt(8 + Math.floor(Math.random() * 4)));
            else
                chars.push(hex.charAt(Math.floor(Math.random() * 16)));
        }
        return chars.join("");
    }

    function pad2(n) {
        return (n < 10 ? "0" : "") + n;
    }

    function formatUnix(n) {
        const date = new Date(n * 1000);
        if (isNaN(date.getTime()))
            throw new Error("Not a valid timestamp");
        const iso = date.toISOString();
        const local = date.getFullYear() + "-" + root.pad2(date.getMonth() + 1) + "-" + root.pad2(date.getDate()) + " " + root.pad2(date.getHours()) + ":" + root.pad2(date.getMinutes()) + ":" + root.pad2(date.getSeconds());
        return Math.floor(n) + "\n" + iso + "\nLocal: " + local;
    }

    function unixToDate(a) {
        const text = String(a).trim();
        if (text === "")
            throw new Error("Enter a Unix timestamp or press Now");
        let n = Number(text);
        if (isNaN(n))
            throw new Error("Not a valid timestamp");
        if (Math.abs(n) >= 1e12)
            n = n / 1000;
        return root.formatUnix(n);
    }

    function dateToUnix(a) {
        const ms = Date.parse(String(a).trim());
        if (isNaN(ms))
            throw new Error("Not a valid date");
        return Math.floor(ms / 1000) + "\n" + ms;
    }

    function unixNow() {
        return root.formatUnix(Date.now() / 1000);
    }

    function colourConvert(a) {
        const text = String(a).trim().toLowerCase();
        let r = 0;
        let g = 0;
        let b = 0;
        const rgbMatch = /^rgb\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)$/.exec(text);
        const csvMatch = /^(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})$/.exec(text);
        if (rgbMatch || csvMatch) {
            const m = rgbMatch || csvMatch;
            r = Number(m[1]);
            g = Number(m[2]);
            b = Number(m[3]);
            if (r > 255 || g > 255 || b > 255)
                throw new Error("Not a colour");
        } else {
            let hex = text;
            if (hex.charAt(0) === "#")
                hex = hex.slice(1);
            if (/^[0-9a-f]{3}$/.test(hex)) {
                r = parseInt(hex.charAt(0) + hex.charAt(0), 16);
                g = parseInt(hex.charAt(1) + hex.charAt(1), 16);
                b = parseInt(hex.charAt(2) + hex.charAt(2), 16);
            } else if (/^[0-9a-f]{6}$/.test(hex)) {
                r = parseInt(hex.slice(0, 2), 16);
                g = parseInt(hex.slice(2, 4), 16);
                b = parseInt(hex.slice(4, 6), 16);
            } else {
                throw new Error("Not a colour");
            }
        }

        let hexOut = "#";
        const parts = [r, g, b];
        for (let i = 0; i < parts.length; i++)
            hexOut += (parts[i] < 16 ? "0" : "") + parts[i].toString(16);

        const rf = r / 255;
        const gf = g / 255;
        const bf = b / 255;
        const max = Math.max(rf, gf, bf);
        const min = Math.min(rf, gf, bf);
        const l = (max + min) / 2;
        let h = 0;
        let s = 0;
        if (max !== min) {
            const d = max - min;
            s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
            if (max === rf)
                h = (gf - bf) / d + (gf < bf ? 6 : 0);
            else if (max === gf)
                h = (bf - rf) / d + 2;
            else
                h = (rf - gf) / d + 4;
            h *= 60;
        }
        const hOut = Math.round(h) % 360;
        const sOut = Math.round(s * 100);
        const lOut = Math.round(l * 100);
        return "hex  " + hexOut + "\nrgb  rgb(" + r + ", " + g + ", " + b + ")\nhsl  hsl(" + hOut + ", " + sOut + "%, " + lOut + "%)";
    }

    function regexTest(a, b) {
        let pattern = String(a);
        let flags = "";
        if (pattern.charAt(0) === "/") {
            const last = pattern.lastIndexOf("/");
            if (last > 0) {
                const candidate = pattern.slice(last + 1);
                if (/^[dgimsuvy]*$/.test(candidate)) {
                    flags = candidate;
                    pattern = pattern.slice(1, last);
                }
            }
        }
        if (pattern === "")
            throw new Error("Enter a pattern");
        if (flags.indexOf("g") === -1)
            flags += "g";
        let re;
        try {
            re = new RegExp(pattern, flags);
        } catch (e) {
            throw new Error("Invalid regex: " + e.message);
        }
        const text = String(b);
        const matches = [];
        let m;
        while ((m = re.exec(text)) !== null) {
            matches.push(m);
            if (m[0].length === 0)
                re.lastIndex++;
        }
        if (matches.length === 0)
            return "No matches";
        const lines = [matches.length + " match(es)"];
        for (let i = 0; i < matches.length; i++) {
            const hit = matches[i];
            let line = "[" + (i + 1) + "] " + JSON.stringify(hit[0]) + " @ " + hit.index;
            if (hit.length > 1)
                line += "  groups: " + JSON.stringify(hit.slice(1));
            lines.push(line);
        }
        return lines.join("\n");
    }

    function diffLines(a, b) {
        const left = String(a) === "" ? [] : String(a).split("\n");
        const right = String(b) === "" ? [] : String(b).split("\n");
        if (left.length > 600 || right.length > 600)
            throw new Error("Too many lines (limit 600)");
        const n = left.length;
        const m = right.length;
        const dp = [];
        for (let i = 0; i <= n; i++) {
            const row = [];
            for (let j = 0; j <= m; j++)
                row.push(0);
            dp.push(row);
        }
        for (let i = n - 1; i >= 0; i--) {
            for (let j = m - 1; j >= 0; j--) {
                if (left[i] === right[j])
                    dp[i][j] = dp[i + 1][j + 1] + 1;
                else
                    dp[i][j] = Math.max(dp[i + 1][j], dp[i][j + 1]);
            }
        }
        const lines = [];
        let added = 0;
        let removed = 0;
        let i = 0;
        let j = 0;
        while (i < n && j < m) {
            if (left[i] === right[j]) {
                lines.push("  " + left[i]);
                i++;
                j++;
            } else if (dp[i + 1][j] >= dp[i][j + 1]) {
                lines.push("- " + left[i]);
                removed++;
                i++;
            } else {
                lines.push("+ " + right[j]);
                added++;
                j++;
            }
        }
        while (i < n) {
            lines.push("- " + left[i]);
            removed++;
            i++;
        }
        while (j < m) {
            lines.push("+ " + right[j]);
            added++;
            j++;
        }
        const summary = added + " added, " + removed + " removed";
        return lines.length > 0 ? summary + "\n" + lines.join("\n") : summary;
    }

    Process {
        id: copyProc

        stdinEnabled: true

        // wl-copy sets the selection only once its stdin closes. Quickshell closes
        // the write channel when stdinEnabled turns false, so write during startup
        // and flip it off right after; the next copy turns it back on before exec.
        onStarted: {
            if (root.pendingCopy !== "") {
                copyProc.write(root.pendingCopy + "\n");
                copyProc.stdinEnabled = false;
                root.pendingCopy = "";
            }
        }
    }

    Timer {
        id: copyTimer

        interval: 1200
        repeat: false
        onTriggered: root.copied = false
    }

    // ---- layout -----------------------------------------------------------

    NumberAnimation {
        id: paneFade

        target: root
        property: "paneOpacity"
        from: 0.35
        to: 1
        duration: Theme.animNormal
        easing.type: Theme.easeEntrance
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        // Left: tool rail on its own well, with an accent bar marking the pick.
        Rectangle {
            Layout.preferredWidth: 170
            Layout.alignment: Qt.AlignTop
            implicitHeight: rail.implicitHeight + 20
            radius: Theme.radiusSm
            color: Theme.bodyLow
            border.color: Theme.rim
            border.width: Theme.borderWidth

            ColumnLayout {
                id: rail

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 2

                Text {
                    Layout.leftMargin: 4
                    Layout.bottomMargin: 4
                    text: "TOOLS"
                    color: Theme.inkFaint
                    font.family: "monospace"
                    font.pixelSize: Theme.fontSm
                    font.letterSpacing: 1.2
                }

                Repeater {
                    model: root.tools

                    delegate: Rectangle {
                        id: toolRow

                        required property var modelData
                        readonly property bool isSelected: root.tool === modelData.id

                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: Theme.radiusSm
                        color: toolRow.isSelected ? Theme.bodyTop : (toolMouse.containsMouse ? Theme.bodyMid : "transparent")

                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: 16
                            radius: 1.5
                            color: Theme.accent
                            visible: toolRow.isSelected
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            Text {
                                text: toolRow.modelData.glyph
                                font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                                font.pixelSize: Theme.fontLg
                                color: toolRow.isSelected ? Theme.accent : Theme.inkFaint
                            }

                            Text {
                                Layout.fillWidth: true
                                text: toolRow.modelData.label
                                color: toolRow.isSelected ? Theme.ink : Theme.inkDim
                                font.pixelSize: Theme.fontSm
                                font.bold: toolRow.isSelected
                                elide: Text.ElideRight
                            }

                        }

                        MouseArea {
                            id: toolMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectTool(toolRow.modelData.id)
                        }

                    }

                }

            }

        }

        // Right: the active tool, its inputs and the result.
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: 10
            opacity: root.paneOpacity

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    implicitWidth: 36
                    implicitHeight: 36
                    radius: Theme.radiusSm
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                    border.width: Theme.borderWidth

                    Text {
                        anchors.centerIn: parent
                        text: root.currentTool.glyph
                        font.family: "MesloLGS Nerd Font, FantasqueSansM Nerd Font, sans-serif"
                        font.pixelSize: Theme.fontLg
                        color: Theme.accent
                    }

                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: root.currentTool.label
                        color: Theme.ink
                        font.pixelSize: Theme.fontLg
                        font.bold: true
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.currentTool.hint
                        color: Theme.inkFaint
                        font.pixelSize: Theme.fontSm
                        wrapMode: Text.WordWrap
                    }

                }

            }

            Text {
                visible: root.currentTool.inputs >= 1
                text: root.currentTool.input1.toUpperCase()
                color: Theme.inkFaint
                font.family: "monospace"
                font.pixelSize: Theme.fontSm
                font.letterSpacing: 1.0
            }

            Rectangle {
                visible: root.currentTool.inputs >= 1
                Layout.fillWidth: true
                Layout.preferredHeight: 86
                radius: Theme.radiusSm
                color: Theme.bodyLow
                border.color: inputA.activeFocus ? Theme.accent : Theme.rim
                border.width: Theme.borderWidth
                clip: true

                ScrollView {
                    id: inputAScroll

                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ScrollBar.vertical.policy: ScrollBar.AsNeeded

                    TextArea {
                        id: inputA

                        width: inputAScroll.availableWidth
                        color: Theme.ink
                        font.family: "monospace"
                        font.pixelSize: Theme.fontSm
                        wrapMode: TextArea.Wrap
                        selectByMouse: true
                        background: null
                    }

                }

                Text {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 10
                    text: "Paste or type…"
                    visible: inputA.text === ""
                    enabled: false
                    color: Theme.inkFaint
                    font.family: "monospace"
                    font.pixelSize: Theme.fontSm
                }

            }

            Text {
                visible: root.currentTool.inputs === 2
                text: root.currentTool.input2.toUpperCase()
                color: Theme.inkFaint
                font.family: "monospace"
                font.pixelSize: Theme.fontSm
                font.letterSpacing: 1.0
            }

            Rectangle {
                visible: root.currentTool.inputs === 2
                Layout.fillWidth: true
                Layout.preferredHeight: 86
                radius: Theme.radiusSm
                color: Theme.bodyLow
                border.color: inputB.activeFocus ? Theme.accent : Theme.rim
                border.width: Theme.borderWidth
                clip: true

                ScrollView {
                    id: inputBScroll

                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ScrollBar.vertical.policy: ScrollBar.AsNeeded

                    TextArea {
                        id: inputB

                        width: inputBScroll.availableWidth
                        color: Theme.ink
                        font.family: "monospace"
                        font.pixelSize: Theme.fontSm
                        wrapMode: TextArea.Wrap
                        selectByMouse: true
                        background: null
                    }

                }

                Text {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 10
                    text: "Paste or type…"
                    visible: inputB.text === ""
                    enabled: false
                    color: Theme.inkFaint
                    font.family: "monospace"
                    font.pixelSize: Theme.fontSm
                }

            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.currentTool.actions

                    delegate: Rectangle {
                        id: actionButton

                        required property var modelData
                        required property int index
                        readonly property bool primary: index === 0

                        implicitWidth: actionLabel.implicitWidth + 28
                        implicitHeight: 30
                        radius: Theme.radiusSm
                        color: actionButton.primary ? (actionMouse.containsMouse ? Theme.accentCyan : Theme.accent) : (actionMouse.containsMouse ? Theme.bodyTop : Theme.bodyLow)
                        border.color: actionButton.primary ? "transparent" : Theme.rim
                        border.width: Theme.borderWidth

                        Text {
                            id: actionLabel

                            anchors.centerIn: parent
                            text: actionButton.modelData.label
                            color: actionButton.primary ? Theme.glass : Theme.ink
                            font.pixelSize: Theme.fontMd
                            font.bold: actionButton.primary
                        }

                        MouseArea {
                            id: actionMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.run(actionButton.modelData.op)
                        }

                    }

                }

            }

            // Output: a card with its own caption bar, status and copy control.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 176
                radius: Theme.radiusSm
                color: Theme.bodyLow
                border.color: Theme.rim
                border.width: Theme.borderWidth
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 8
                        Layout.topMargin: 8
                        Layout.bottomMargin: 6
                        spacing: 8

                        Text {
                            text: "OUTPUT"
                            color: Theme.inkFaint
                            font.family: "monospace"
                            font.pixelSize: Theme.fontSm
                            font.letterSpacing: 1.2
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            visible: root.output !== ""
                            text: root.outputError ? "error" : root.output.length + " chars"
                            color: root.outputError ? Theme.danger : Theme.inkFaint
                            font.family: "monospace"
                            font.pixelSize: Theme.fontSm
                        }

                        Rectangle {
                            id: copyButton

                            implicitWidth: copyLabel.implicitWidth + 20
                            implicitHeight: 24
                            radius: Theme.radiusSm
                            color: copyMouse.containsMouse && root.output !== "" ? Theme.bodyTop : "transparent"
                            border.color: Theme.rim
                            border.width: Theme.borderWidth
                            opacity: root.output === "" ? 0.45 : 1

                            Text {
                                id: copyLabel

                                anchors.centerIn: parent
                                text: root.copied ? "Copied" : "Copy"
                                color: Theme.ink
                                font.family: "monospace"
                                font.pixelSize: Theme.fontSm
                            }

                            MouseArea {
                                id: copyMouse

                                anchors.fill: parent
                                enabled: root.output !== ""
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.copyOutput()
                            }

                        }

                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 10
                        Layout.rightMargin: 10
                        implicitHeight: 1
                        color: Theme.rim
                        opacity: 0.5
                    }

                    ScrollView {
                        id: outputScroll

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        Layout.bottomMargin: 8
                        clip: true
                        contentWidth: availableWidth
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        ScrollBar.vertical.policy: ScrollBar.AsNeeded

                        TextArea {
                            id: outputArea

                            width: outputScroll.availableWidth
                            text: root.output
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextArea.Wrap
                            font.family: "monospace"
                            font.pixelSize: Theme.fontSm
                            color: root.outputError ? Theme.danger : Theme.ink
                            background: null
                        }

                    }

                }

                Text {
                    anchors.fill: parent
                    anchors.margins: 12
                    anchors.topMargin: 46
                    text: "Result appears here"
                    visible: root.output === ""
                    enabled: false
                    color: Theme.inkFaint
                    font.pixelSize: Theme.fontSm
                }

            }

        }

    }

}
