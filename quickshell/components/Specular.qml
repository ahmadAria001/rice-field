import "../theme"
import QtQuick

// A soft highlight that follows the pointer across a card's surface, clipped to
// the card's rounded rect so it reads as glass catching light. It takes no input:
// the card feeds it pointer positions through `follow`/`leave`, or points it at an
// existing MouseArea with `mouse`, so whatever MouseArea the card already has
// keeps working.
Item {
    id: root

    // Optional: an already-hovering MouseArea covering the same area. When set the
    // highlight follows it directly and active/pointerX/pointerY can be left alone.
    property Item mouse: null
    property real radius: Theme.radiusMd
    // Falloff radius of the glow, in pixels.
    property real size: 160
    property real maxOpacity: 0.13
    property color coreColor: Theme.ice
    property color midColor: Theme.accentCyan

    // Pointer position in this item's coordinates, or (-1, -1) when away.
    property real pointerX: -1
    property real pointerY: -1
    // While false the highlight fades out; feedback such as a drag can pin it.
    property bool active: false

    readonly property bool live: root.mouse ? root.mouse.containsMouse : (root.active && root.pointerX >= 0)
    readonly property real px: root.mouse ? root.mouse.mouseX : root.pointerX
    readonly property real py: root.mouse ? root.mouse.mouseY : root.pointerY

    opacity: root.live ? 1 : 0

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.animNormal
            easing.type: Theme.easeGeneral
        }
    }

    function follow(x, y) {
        root.pointerX = x;
        root.pointerY = y;
        canvas.requestPaint();
    }

    onPxChanged: canvas.requestPaint()
    onPyChanged: canvas.requestPaint()

    function leave() {
        root.active = false;
    }

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (!root.live || root.px < 0)
                return;

            const r = Math.min(root.radius, Math.min(width, height) / 2);
            ctx.beginPath();
            ctx.moveTo(r, 0);
            ctx.lineTo(width - r, 0);
            ctx.arcTo(width, 0, width, r, r);
            ctx.lineTo(width, height - r);
            ctx.arcTo(width, height, width - r, height, r);
            ctx.lineTo(r, height);
            ctx.arcTo(0, height, 0, height - r, r);
            ctx.lineTo(0, r);
            ctx.arcTo(0, 0, r, 0, r);
            ctx.closePath();
            ctx.clip();

            const core = root.coreColor;
            const mid = root.midColor;
            const g = ctx.createRadialGradient(root.px, root.py, 0, root.px, root.py, root.size);
            g.addColorStop(0, Qt.rgba(core.r, core.g, core.b, root.maxOpacity));
            g.addColorStop(0.45, Qt.rgba(mid.r, mid.g, mid.b, root.maxOpacity * 0.4));
            g.addColorStop(1, Qt.rgba(mid.r, mid.g, mid.b, 0));
            ctx.fillStyle = g;
            ctx.fillRect(0, 0, width, height);
        }
    }

}
