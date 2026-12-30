import "../theme"
import QtQuick
import QtQuick.Shapes

// A small history line for a 0..1 series. The newest sample sits at the right
// edge, so the eye always reads "now" in the same place. Values arrive through
// `push`, which keeps a bounded ring of samples: a sparkline is a moving window,
// not a growing array.
Item {
    id: root

    property int capacity: 40
    // 0..1, the value at each sample.
    property var samples: []
    property color color: Theme.accent

    // The optional fill under the line. Off by default: on a 3px rule in a pill
    // the line alone reads, and a fill would just muddy the surface.
    property bool filled: false

    readonly property real sampleW: root.capacity > 1 ? root.width / (root.capacity - 1) : root.width
    readonly property real maxValue: 1

    function push(value) {
        const v = Math.max(0, Math.min(1, Number(value) || 0));
        const next = root.samples.length >= root.capacity ? root.samples.slice(1) : root.samples.slice();
        next.push(v);
        root.samples = next;
    }

    function clear() {
        root.samples = [];
    }

    // Builds the polyline from the samples, left-aligned in the window: a young
    // series grows from the left and the newest point is always at its right end.
    function linePath() {
        const list = root.samples;
        const n = list.length;
        if (n === 0)
            return "";

        const w = root.width;
        const h = root.height;
        const pad = 1;
        const usable = h - pad * 2;
        const x0 = w - (n - 1) * root.sampleW;

        let d = "";
        for (let i = 0; i < n; i++) {
            const x = x0 + i * root.sampleW;
            const y = pad + usable * (1 - Math.max(0, Math.min(1, list[i])));
            d += (i === 0 ? "M" : " L") + x.toFixed(1) + " " + y.toFixed(1);
        }
        return d;
    }

    function fillPath() {
        const list = root.samples;
        const n = list.length;
        if (n < 2)
            return "";

        const line = root.linePath();
        const bottom = root.height.toFixed(1);
        return line + " L" + root.width.toFixed(1) + " " + bottom + " L" + (root.width - (n - 1) * root.sampleW).toFixed(1) + " " + bottom + " Z";
    }

    implicitHeight: 18

    Shape {
        anchors.fill: parent
        visible: root.filled && root.samples.length > 1

        ShapePath {
            strokeWidth: 0
            fillColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.16)
            PathSvg {
                path: root.fillPath()
            }
        }
    }

    Shape {
        anchors.fill: parent
        visible: root.samples.length > 1

        ShapePath {
            strokeColor: root.color
            strokeWidth: 1.4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: root.linePath()
            }
        }
    }

}
