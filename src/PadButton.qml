import QtQuick
import QtQuick.Controls

// One button on the drawing: its own name, and under it what it sends.
Rectangle {
    id: button

    required property string source
    required property string label
    // The Xbox name to show underneath; empty shows a dash.
    required property string sends
    required property bool selected
    required property bool held
    signal picked()

    objectName: "pad-" + source
    color: held ? theme.accent : theme.background
    border.width: selected ? 3 : 1
    border.color: selected ? (held ? theme.foreground : theme.accent) : theme.colors.muted || theme.foreground

    Column {
        anchors.centerIn: parent
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: button.label
            font.pixelSize: 15
            font.bold: true
            color: button.held ? theme.accentForeground : theme.foreground
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: button.sends === "" ? "–" : button.sends
            font.pixelSize: 11
            color: button.held ? theme.accentForeground : Qt.alpha(theme.foreground, 0.75)
        }
    }

    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: button.picked() }
}
