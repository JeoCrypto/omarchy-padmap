import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

// One button on the drawing: its own name, and under it what it sends.
Item {
    id: button

    required property string source
    required property string label
    // The Xbox name to show underneath; empty shows a dash.
    required property string sends
    // Set for Xbox's A, B, X and Y, which have a color of their own.
    property color tint: "transparent"
    // round, stick, arm (of the d-pad), trigger, shoulder or back
    required property string kind
    required property bool selected
    required property bool held
    signal picked()

    readonly property bool tinted: tint.a > 0
    readonly property color line: theme.colors.muted || theme.foreground
    readonly property color ink: held ? theme.accentForeground : theme.foreground

    objectName: "pad-" + source

    function readableOn(c) {
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.55 ? "black" : "white"
    }

    Rectangle {
        id: face
        readonly property real corner: button.kind === "round" || button.kind === "stick" ? width / 2
            : button.kind === "arm" ? 0 : 10
        // The shoulders curve down toward the outside of the controller.
        readonly property bool onLeft: button.x < 300
        readonly property bool upper: button.kind === "trigger" || button.kind === "shoulder"
        anchors.fill: parent
        radius: corner
        topLeftRadius: upper && onLeft ? 24 : corner
        topRightRadius: upper && !onLeft ? 24 : corner
        color: button.held ? theme.accent : button.kind === "arm" ? "transparent" : theme.background
        // A back button's outline is dashed, and drawn below.
        border.width: button.selected ? 3 : button.kind === "arm" || button.kind === "back" ? 0 : 1
        border.color: button.selected ? (button.held ? theme.foreground : theme.accent) : button.line
    }

    Shape {
        anchors.fill: parent
        visible: button.kind === "back" && !button.selected
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: button.line
            strokeWidth: 1.5
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 2]
            fillColor: "transparent"
            PathRectangle { x: 0.75; y: 0.75; width: button.width - 1.5; height: button.height - 1.5; radius: 10 }
        }
    }

    // The rim of a stick's cap.
    Rectangle {
        visible: button.kind === "stick"
        anchors.fill: parent
        anchors.margins: 9
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Qt.alpha(button.held ? theme.accentForeground : button.line, 0.6)
    }

    Column {
        anchors.centerIn: parent
        spacing: button.tinted ? 1 : 0
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: button.label
            font.pixelSize: 15
            font.bold: true
            color: button.ink
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: button.tinted ? 17 : caption.implicitWidth
            height: button.tinted ? 17 : caption.implicitHeight
            radius: width / 2
            color: button.tint
            Label {
                id: caption
                anchors.centerIn: parent
                text: button.sends === "" ? "–" : button.sends
                font.pixelSize: button.tinted ? 11 : 12
                font.bold: button.tinted
                color: button.tinted ? button.readableOn(button.tint) : Qt.alpha(button.ink, 0.8)
            }
        }
    }

    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: button.picked() }
}
