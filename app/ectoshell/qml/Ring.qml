import QtQuick
import QtQuick.Shapes

// How full something is, as a small ring (the mock's ring()): a session's context window. It turns to Warning
// from 80 percent.
Item {
    id: ring
    property real percent: 0
    readonly property bool hot: percent >= 80
    width: 14
    height: 14
    // Shape's own edges are not smoothed; drawing the item through a multisampled layer smooths them.
    layer.enabled: true
    layer.samples: 4
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.GeometryRenderer
        ShapePath {
            strokeWidth: 2.5
            strokeColor: Theme.borderStrong
            fillColor: "transparent"
            PathAngleArc { centerX: 7; centerY: 7; radiusX: 5; radiusY: 5; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeWidth: 2.5
            strokeColor: ring.hot ? Theme.warning : Theme.fgMuted
            fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            PathAngleArc { centerX: 7; centerY: 7; radiusX: 5; radiusY: 5; startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(100, ring.percent)) / 100 }
        }
    }
}
