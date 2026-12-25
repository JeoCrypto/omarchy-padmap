import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes

ApplicationWindow {
    id: win
    width: 1080
    height: 680
    minimumWidth: 860
    minimumHeight: 600
    visible: true
    title: "Padmap"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    // Themes' own muted text can be too faint to read at this size.
    readonly property color quiet: Qt.alpha(theme.foreground, 0.75)

    property string selected: "B"

    // Where each button sits on a 600 by 400 drawing, in the order the arrow
    // keys visit them. Round ones have w equal to h.
    readonly property var buttons: [
        { id: "ZL", label: "ZL", x: 80, y: 0, w: 96, h: 40 },
        { id: "L", label: "L", x: 80, y: 46, w: 96, h: 40 },
        { id: "Minus", label: "−", x: 196, y: 104, w: 44, h: 44 },
        { id: "LStick", label: "L", x: 92, y: 130, w: 76, h: 76 },
        { id: "Up", label: "↑", x: 196, y: 206, w: 44, h: 44 },
        { id: "Left", label: "←", x: 150, y: 252, w: 44, h: 44 },
        { id: "Right", label: "→", x: 242, y: 252, w: 44, h: 44 },
        { id: "Down", label: "↓", x: 196, y: 298, w: 44, h: 44 },
        { id: "GL", label: "GL", x: 40, y: 300, w: 54, h: 44 },
        { id: "Capture", label: "■", x: 250, y: 150, w: 44, h: 44 },
        { id: "Home", label: "⌂", x: 306, y: 150, w: 44, h: 44 },
        { id: "C", label: "C", x: 306, y: 202, w: 44, h: 44 },
        { id: "Plus", label: "+", x: 360, y: 104, w: 44, h: 44 },
        { id: "ZR", label: "ZR", x: 424, y: 0, w: 96, h: 40 },
        { id: "R", label: "R", x: 424, y: 46, w: 96, h: 40 },
        { id: "X", label: "X", x: 446, y: 98, w: 48, h: 48 },
        { id: "Y", label: "Y", x: 398, y: 146, w: 48, h: 48 },
        { id: "A", label: "A", x: 494, y: 146, w: 48, h: 48 },
        { id: "B", label: "B", x: 446, y: 194, w: 48, h: 48 },
        { id: "RStick", label: "R", x: 352, y: 256, w: 76, h: 76 },
        { id: "GR", label: "GR", x: 506, y: 300, w: 54, h: 44 }
    ]
    readonly property var targets: ["A", "B", "X", "Y", "LB", "RB", "LT", "RT", "LS", "RS",
                                    "View", "Menu", "Up", "Down", "Left", "Right", "Xbox", ""]
    readonly property var arrows: ({ Up: "↑", Down: "↓", Left: "←", Right: "→" })

    function sourceName(id) {
        switch (id) {
        case "LStick": return qsTr("Left stick click")
        case "RStick": return qsTr("Right stick click")
        case "Up": return qsTr("D-pad up")
        case "Down": return qsTr("D-pad down")
        case "Left": return qsTr("D-pad left")
        case "Right": return qsTr("D-pad right")
        case "Minus": return "−"
        case "Plus": return "+"
        case "GL": return qsTr("GL, on the back")
        case "GR": return qsTr("GR, on the back")
        default: return id
        }
    }
    function targetName(id) {
        return id === "" ? qsTr("Nothing") : arrows[id] || id
    }
    function step(list, current, by) {
        return list[(list.indexOf(current) + by + list.length) % list.length]
    }
    function selectNext(by) {
        selected = step(buttons.map(b => b.id), selected, by)
    }
    function sendNext(by) {
        backend.assign(selected, step(targets, backend.map[selected], by))
    }

    // Pressing a button on the controller picks it here.
    Connections {
        target: backend
        function onButtonPressed(source) { win.selected = source }
    }

    Shortcut { sequence: "?"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "Down"; onActivated: win.selectNext(1) }
    Shortcut { sequence: "Up"; onActivated: win.selectNext(-1) }
    Shortcut { sequence: "Right"; enabled: backend.running; onActivated: win.sendNext(win.rightToLeft ? -1 : 1) }
    Shortcut { sequence: "Left"; enabled: backend.running; onActivated: win.sendNext(win.rightToLeft ? 1 : -1) }
    Shortcut { sequence: "P"; onActivated: backend.applyPreset("position") }
    Shortcut { sequence: "L"; onActivated: backend.applyPreset("letter") }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: backend.undo() }
    Shortcut { sequences: [StandardKey.Redo]; onActivated: backend.redo() }

    // A highlighted button colors its caption by Material's own rule, so it
    // can't read on every accent; this one uses the theme's.
    component Choice: Button {
        id: choice
        property bool chosen: false
        highlighted: chosen
        flat: !chosen
        focusPolicy: Qt.NoFocus
        leftPadding: 4
        rightPadding: 4
        Material.roundedScale: theme.radius
        contentItem: Label {
            text: choice.text
            font: choice.font
            color: choice.chosen ? theme.accentForeground : theme.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        // Without the service there is nothing to map: say how to start it.
        ColumnLayout {
            objectName: "stopped"
            visible: !backend.running
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 560)
            spacing: 12

            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                font.pixelSize: 24
                text: backend.denied ? qsTr("You can't change the controller") : qsTr("The controller service isn't running")
            }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                color: win.quiet
                text: backend.denied ? qsTr("Only administrators of this computer can.") : qsTr("Start it in a terminal with:")
            }
            TextEdit {
                visible: !backend.denied
                Layout.alignment: Qt.AlignHCenter
                readOnly: true
                selectByMouse: true
                color: theme.foreground
                selectionColor: theme.accent
                selectedTextColor: theme.accentForeground
                font.family: "monospace"
                text: "sudo systemctl start switch2-xpad-wireless"
            }
        }

        RowLayout {
            objectName: "mapper"
            visible: backend.running
            anchors.fill: parent
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 16

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Rectangle {
                            implicitWidth: 10
                            implicitHeight: 10
                            radius: 5
                            color: backend.connected ? theme.colors.green || theme.accent : theme.colors.muted || theme.foreground
                        }
                        Label {
                            objectName: "status"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: !backend.connected ? qsTr("Hold SYNC on the controller, or plug it in")
                                : backend.wired ? qsTr("Connected with a cable") : qsTr("Connected over Bluetooth")
                        }
                    }

                    // The drawing keeps left on the left in every language.
                    Item {
                        id: stage
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        LayoutMirroring.enabled: false
                        LayoutMirroring.childrenInherit: true

                        Item {
                            anchors.centerIn: parent
                            width: 600
                            height: 400
                            scale: Math.min(stage.width / width, stage.height / height)

                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: theme.colors.darker_background || theme.background
                                    strokeColor: theme.colors.muted || theme.foreground
                                    strokeWidth: 1.5
                                    startX: 120; startY: 92
                                    PathLine { x: 480; y: 92 }
                                    PathCubic { control1X: 560; control1Y: 92; control2X: 572; control2Y: 190; x: 588; y: 290 }
                                    PathCubic { control1X: 600; control1Y: 380; control2X: 530; control2Y: 420; x: 478; y: 352 }
                                    PathLine { x: 122; y: 352 }
                                    PathCubic { control1X: 70; control1Y: 420; control2X: 0; control2Y: 380; x: 12; y: 290 }
                                    PathCubic { control1X: 28; control1Y: 190; control2X: 40; control2Y: 92; x: 120; y: 92 }
                                }
                            }

                            Repeater {
                                model: win.buttons
                                delegate: PadButton {
                                    required property var modelData
                                    x: modelData.x
                                    y: modelData.y
                                    width: modelData.w
                                    height: modelData.h
                                    // Real buttons are round; the d-pad and the shoulder and back ones aren't.
                                    radius: width === height && !win.arrows[modelData.id] ? width / 2 : Math.min(8, theme.radius)
                                    source: modelData.id
                                    label: modelData.label
                                    sends: win.arrows[backend.map[modelData.id]] || backend.map[modelData.id] || ""
                                    selected: win.selected === modelData.id
                                    held: backend.pressed.indexOf(modelData.id) >= 0
                                    onPicked: win.selected = modelData.id
                                }
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: win.quiet
                        text: qsTr("Large: your controller. Small: what the game gets.")
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 320
                Layout.fillHeight: true
                color: theme.colors.lighter_background || theme.background

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 12

                    Label {
                        objectName: "selectedName"
                        Layout.fillWidth: true
                        text: win.sourceName(win.selected)
                        font.pixelSize: 24
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("sends this Xbox button:")
                        color: win.quiet
                        wrapMode: Text.Wrap
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        uniformCellWidths: true
                        columnSpacing: 4
                        rowSpacing: 0
                        Repeater {
                            model: win.targets
                            delegate: Choice {
                                required property string modelData
                                objectName: "target-" + modelData
                                Layout.fillWidth: true
                                Layout.columnSpan: modelData === "" ? 3 : 1
                                text: win.targetName(modelData)
                                chosen: backend.map[win.selected] === modelData
                                onClicked: backend.assign(win.selected, modelData)
                            }
                        }
                    }
                    Label {
                        objectName: "problem"
                        visible: backend.failed
                        Layout.fillWidth: true
                        text: qsTr("The change couldn't be saved.")
                        color: theme.colors.red || theme.foreground
                        wrapMode: Text.Wrap
                    }

                    Item { Layout.fillHeight: true }

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("A, B, X and Y")
                        color: win.quiet
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Choice {
                            objectName: "position"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            text: qsTr("By position")
                            chosen: backend.preset === "position"
                            onClicked: backend.applyPreset("position")
                        }
                        Choice {
                            objectName: "letter"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            text: qsTr("By letter")
                            chosen: backend.preset === "letter"
                            onClicked: backend.applyPreset("letter")
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Press ? for shortcuts")
                        color: win.quiet
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 8
            // A popup is not an Item and doesn't inherit the window's
            // mirroring, so its content opts in.
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "↑ ↓", action: qsTr("Pick a controller button") },
                    { keys: "← →", action: qsTr("Change what it sends") },
                    { keys: "P", action: qsTr("Match A, B, X and Y by position") },
                    { keys: "L", action: qsTr("Match A, B, X and Y by letter") },
                    { keys: "Ctrl+Z", action: qsTr("Undo") },
                    { keys: "Ctrl+Shift+Z", action: qsTr("Redo") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 110
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                    }
                    Label { text: modelData.action }
                }
            }
        }
    }
}
