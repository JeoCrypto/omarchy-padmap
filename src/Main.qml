import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes

ApplicationWindow {
    id: win
    width: 1080
    height: 760
    minimumWidth: 600
    minimumHeight: 720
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

    // Side by side when there is room; tiled to half a screen, the controls go
    // under the controller so it keeps the full width.
    readonly property bool wide: width >= 960

    // Xbox's own colors for its four face buttons, in the theme's shades.
    readonly property var faceColors: ({ A: theme.colors.green || "#3a9b35", B: theme.colors.red || "#d13b32",
                                         X: theme.colors.blue || "#2f6fd0", Y: theme.colors.yellow || "#e0a800" })

    // Where each button sits on a 600 by 410 drawing, in the order the arrow
    // keys visit them.
    readonly property var buttons: [
        { id: "ZL", label: "ZL", kind: "trigger", x: 88, y: 2, w: 100, h: 42 },
        { id: "L", label: "L", kind: "shoulder", x: 66, y: 48, w: 134, h: 44 },
        { id: "Minus", label: "−", kind: "round", x: 200, y: 108, w: 44, h: 44 },
        { id: "LStick", label: "L", kind: "stick", x: 88, y: 124, w: 84, h: 84 },
        { id: "Up", label: "↑", kind: "arm", x: 190, y: 204, w: 44, h: 44 },
        { id: "Left", label: "←", kind: "arm", x: 146, y: 248, w: 44, h: 44 },
        { id: "Right", label: "→", kind: "arm", x: 234, y: 248, w: 44, h: 44 },
        { id: "Down", label: "↓", kind: "arm", x: 190, y: 292, w: 44, h: 44 },
        { id: "GL", label: "GL", kind: "back", x: 42, y: 308, w: 56, h: 44 },
        { id: "Capture", label: "■", kind: "round", x: 252, y: 152, w: 44, h: 44 },
        { id: "Home", label: "⌂", kind: "round", x: 304, y: 152, w: 44, h: 44 },
        { id: "C", label: "C", kind: "round", x: 304, y: 204, w: 44, h: 44 },
        { id: "Plus", label: "+", kind: "round", x: 356, y: 108, w: 44, h: 44 },
        { id: "ZR", label: "ZR", kind: "trigger", x: 412, y: 2, w: 100, h: 42 },
        { id: "R", label: "R", kind: "shoulder", x: 400, y: 48, w: 134, h: 44 },
        { id: "X", label: "X", kind: "round", x: 446, y: 100, w: 48, h: 48 },
        { id: "Y", label: "Y", kind: "round", x: 398, y: 148, w: 48, h: 48 },
        { id: "A", label: "A", kind: "round", x: 494, y: 148, w: 48, h: 48 },
        { id: "B", label: "B", kind: "round", x: 446, y: 196, w: 48, h: 48 },
        { id: "RStick", label: "R", kind: "stick", x: 348, y: 254, w: 84, h: 84 },
        { id: "GR", label: "GR", kind: "back", x: 502, y: 308, w: 56, h: 44 }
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
    function percent(value) {
        return qsTr("%1%").arg(value.toLocaleString(Qt.locale(), "f", 0))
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

    // Off while a profile is being named or removed.
    readonly property bool keys: !naming.opened && !removing.opened
    function nameProfile(renaming) {
        naming.renaming = renaming
        naming.open()
    }

    Shortcut { sequence: "N"; enabled: win.keys && backend.running; onActivated: win.nameProfile(false) }
    Shortcut { sequence: "F2"; enabled: win.keys && backend.running; onActivated: win.nameProfile(true) }
    Shortcut { sequence: "Delete"; enabled: win.keys && backend.profiles.length > 1; onActivated: removing.open() }
    Shortcut { sequence: "T"; enabled: win.keys; onActivated: backend.testRumble() }
    Instantiator {
        model: 9
        delegate: Shortcut {
            required property int index
            sequence: String(index + 1)
            enabled: win.keys && index < backend.profiles.length
            onActivated: backend.profile = backend.profiles[index]
        }
    }
    Shortcut { sequence: "?"; enabled: win.keys; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; enabled: win.keys; onActivated: Qt.quit() }
    Shortcut { sequence: "Down"; enabled: win.keys; onActivated: win.selectNext(1) }
    Shortcut { sequence: "Up"; enabled: win.keys; onActivated: win.selectNext(-1) }
    Shortcut { sequence: "Right"; enabled: win.keys && backend.running; onActivated: win.sendNext(win.rightToLeft ? -1 : 1) }
    Shortcut { sequence: "Left"; enabled: win.keys && backend.running; onActivated: win.sendNext(win.rightToLeft ? 1 : -1) }
    Shortcut { sequence: "P"; enabled: win.keys; onActivated: backend.applyPreset("position") }
    Shortcut { sequence: "L"; enabled: win.keys; onActivated: backend.applyPreset("letter") }
    Shortcut { sequence: "U"; enabled: win.keys; onActivated: backend.original = !backend.original }
    Shortcut { sequences: [StandardKey.Undo]; enabled: win.keys; onActivated: backend.undo() }
    Shortcut { sequences: [StandardKey.Redo]; enabled: win.keys; onActivated: backend.redo() }

    // A highlighted button colors its caption by Material's own rule, so it
    // can't read on every accent; this one uses the theme's.
    component Choice: Button {
        id: choice
        property bool chosen: false
        // A choice of its own rather than one of several.
        property bool outlined: false
        flat: true
        focusPolicy: Qt.NoFocus
        implicitHeight: 36
        topInset: 0
        bottomInset: 0
        leftPadding: 8
        rightPadding: 8
        background: Rectangle {
            radius: theme.radius
            color: choice.chosen ? theme.accent
                : Qt.alpha(theme.foreground, choice.down ? 0.16 : choice.hovered ? 0.1 : choice.outlined ? 0 : 0.05)
            border.width: choice.outlined && !choice.chosen ? 1 : 0
            border.color: Qt.alpha(theme.foreground, 0.25)
        }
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

    component Heading: Label {
        Layout.fillWidth: true
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    // Material draws a dot for every step, so the steps are taken here.
    component Level: Slider {
        property int step: 1
        readonly property int stepped: Math.round(value / step) * step
        Layout.fillWidth: true
        implicitHeight: 32
        focusPolicy: Qt.NoFocus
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

        ColumnLayout {
            objectName: "mapper"
            visible: backend.running
            anchors.fill: parent
            anchors.margins: 20
            spacing: 14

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
                Label {
                    objectName: "battery"
                    visible: backend.battery >= 0
                    text: qsTr("Battery about %1%").arg(backend.battery.toLocaleString(Qt.locale(), "f", 0))
                    color: backend.battery <= 10 ? theme.colors.red || theme.foreground : win.quiet
                }
                Choice {
                    objectName: "helpButton"
                    outlined: true
                    implicitWidth: 36
                    text: "?"
                    onClicked: help.open()
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: backend.profiles
                    delegate: Choice {
                        required property string modelData
                        objectName: "profile-" + modelData
                        leftPadding: 16
                        rightPadding: 16
                        text: modelData
                        chosen: backend.profile === modelData
                        onClicked: backend.profile = modelData
                    }
                }
                Choice {
                    objectName: "newProfile"
                    visible: backend.profiles.length < 12
                    outlined: true
                    leftPadding: 16
                    rightPadding: 16
                    text: qsTr("New profile")
                    onClicked: win.nameProfile(false)
                }
                Choice {
                    objectName: "renameProfile"
                    outlined: true
                    leftPadding: 16
                    rightPadding: 16
                    text: qsTr("Rename")
                    onClicked: win.nameProfile(true)
                }
                Choice {
                    objectName: "removeProfile"
                    visible: backend.profiles.length > 1
                    outlined: true
                    leftPadding: 16
                    rightPadding: 16
                    text: qsTr("Remove")
                    onClicked: removing.open()
                }
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: win.wide ? 2 : 1
                columnSpacing: 20
                rowSpacing: 14

                // The drawing keeps left on the left in every language.
                Item {
                    id: stage
                    objectName: "stage"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 200
                    LayoutMirroring.enabled: false
                    LayoutMirroring.childrenInherit: true

                    Label {
                        id: legend
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: win.quiet
                        text: qsTr("Large: your controller. Small: what the game gets.")
                    }
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (legend.y - 8 - height) / 2
                        width: 600
                        height: 410
                        scale: Math.min(stage.width / width, (legend.y - 8) / height)

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                fillColor: theme.colors.darker_background || theme.background
                                strokeColor: theme.colors.muted || theme.foreground
                                strokeWidth: 1.5
                                startX: 130; startY: 88
                                PathLine { x: 470; y: 88 }
                                PathCubic { control1X: 524; control1Y: 88; control2X: 554; control2Y: 110; x: 568; y: 160 }
                                PathCubic { control1X: 584; control1Y: 214; control2X: 598; control2Y: 290; x: 597; y: 342 }
                                PathCubic { control1X: 596; control1Y: 410; control2X: 532; control2Y: 424; x: 500; y: 378 }
                                PathCubic { control1X: 480; control1Y: 352; control2X: 462; control2Y: 348; x: 430; y: 348 }
                                PathLine { x: 170; y: 348 }
                                PathCubic { control1X: 138; control1Y: 348; control2X: 120; control2Y: 352; x: 100; y: 378 }
                                PathCubic { control1X: 68; control1Y: 424; control2X: 4; control2Y: 410; x: 3; y: 342 }
                                PathCubic { control1X: 2; control1Y: 290; control2X: 16; control2Y: 214; x: 32; y: 160 }
                                PathCubic { control1X: 46; control1Y: 110; control2X: 76; control2Y: 88; x: 130; y: 88 }
                            }
                            // The d-pad is one piece; its arms are the buttons.
                            ShapePath {
                                fillColor: theme.background
                                strokeColor: theme.colors.muted || theme.foreground
                                strokeWidth: 1
                                joinStyle: ShapePath.RoundJoin
                                PathPolyline {
                                    path: [Qt.point(190, 204), Qt.point(234, 204), Qt.point(234, 248), Qt.point(278, 248),
                                           Qt.point(278, 292), Qt.point(234, 292), Qt.point(234, 336), Qt.point(190, 336),
                                           Qt.point(190, 292), Qt.point(146, 292), Qt.point(146, 248), Qt.point(190, 248),
                                           Qt.point(190, 204)]
                                }
                            }
                        }

                        Repeater {
                            model: win.buttons
                            delegate: PadButton {
                                required property var modelData
                                readonly property string target: backend.map[modelData.id] || ""
                                // The body covers the shoulders' lower edge.
                                z: modelData.kind === "shoulder" ? -1 : 0
                                x: modelData.x
                                y: modelData.y
                                width: modelData.w
                                height: modelData.h
                                kind: modelData.kind
                                source: modelData.id
                                label: modelData.label
                                sends: win.arrows[target] || target
                                tint: win.faceColors[target] || "transparent"
                                selected: win.selected === modelData.id
                                held: backend.pressed.indexOf(modelData.id) >= 0
                                onPicked: win.selected = modelData.id
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: !win.wide
                    Layout.preferredWidth: 340
                    Layout.fillHeight: win.wide
                    Layout.preferredHeight: controls.implicitHeight + 32
                    color: theme.colors.lighter_background || theme.background
                    radius: theme.radius

                    ColumnLayout {
                        id: controls
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Label {
                                objectName: "selectedName"
                                text: win.sourceName(win.selected)
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignBaseline
                                text: qsTr("sends this Xbox button:")
                                color: win.quiet
                                elide: Text.ElideRight
                            }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: win.wide ? 4 : 9
                            uniformCellWidths: true
                            columnSpacing: 6
                            rowSpacing: 6
                            Repeater {
                                model: win.targets
                                delegate: Choice {
                                    id: targetChoice
                                    required property string modelData
                                    readonly property color tint: win.faceColors[modelData] || "transparent"
                                    objectName: "target-" + modelData
                                    Layout.fillWidth: true
                                    Layout.columnSpan: modelData === "" && win.wide ? 3 : 1
                                    leftPadding: 2
                                    rightPadding: 2
                                    text: win.targetName(modelData)
                                    chosen: backend.map[win.selected] === modelData
                                    onClicked: backend.assign(win.selected, modelData)
                                    Rectangle {
                                        visible: targetChoice.tint.a > 0
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: 3
                                        radius: Math.min(1.5, theme.radius)
                                        color: targetChoice.tint
                                    }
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

                        Item { Layout.fillHeight: true; Layout.minimumHeight: 4 }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: win.wide ? 1 : 2
                            uniformCellWidths: true
                            columnSpacing: 24
                            rowSpacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Heading { text: qsTr("A, B, X and Y") }
                                RowLayout {
                                    spacing: 6
                                    Choice {
                                        objectName: "letter"
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: qsTr("By letter")
                                        chosen: backend.preset === "letter"
                                        onClicked: backend.applyPreset("letter")
                                    }
                                    Choice {
                                        objectName: "position"
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: qsTr("By position")
                                        chosen: backend.preset === "position"
                                        onClicked: backend.applyPreset("position")
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Heading { text: qsTr("With a cable, games see") }
                                RowLayout {
                                    spacing: 6
                                    Choice {
                                        objectName: "xbox"
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: qsTr("Xbox pad")
                                        chosen: !backend.original
                                        onClicked: backend.original = false
                                    }
                                    Choice {
                                        objectName: "original"
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: qsTr("Original")
                                        chosen: backend.original
                                        onClicked: backend.original = true
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                RowLayout {
                                    Heading { text: qsTr("Rumble") }
                                    Label { text: win.percent(rumble.pressed ? rumble.stepped : backend.rumble); color: win.quiet }
                                }
                                RowLayout {
                                    spacing: 6
                                    Level {
                                        id: rumble
                                        objectName: "rumble"
                                        to: 100
                                        step: 10
                                        value: backend.rumble
                                        onMoved: backend.rumble = stepped
                                    }
                                    Choice {
                                        objectName: "tryRumble"
                                        implicitHeight: 32
                                        leftPadding: 14
                                        rightPadding: 14
                                        enabled: backend.connected
                                        opacity: enabled ? 1 : 0.5
                                        outlined: true
                                        text: qsTr("Try it")
                                        onClicked: backend.testRumble()
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                RowLayout {
                                    Heading { text: qsTr("Stick dead zone") }
                                    Label { text: win.percent(deadzone.pressed ? deadzone.stepped : backend.deadzone); color: win.quiet }
                                }
                                Level {
                                    id: deadzone
                                    objectName: "deadzone"
                                    to: 30
                                    value: backend.deadzone
                                    onMoved: backend.deadzone = stepped
                                }
                            }
                        }
                        Label {
                            objectName: "originalNote"
                            visible: backend.original
                            Layout.fillWidth: true
                            text: qsTr("With a cable your map is off, and Xbox Cloud Gaming may not work. Bluetooth is always an Xbox pad.")
                            color: win.quiet
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: naming
        objectName: "naming"
        property bool renaming: false
        readonly property bool valid: backend.canName(nameField.text)
        function accept() {
            if (!valid)
                return
            if (renaming)
                backend.renameProfile(nameField.text)
            else
                backend.addProfile(nameField.text)
            close()
        }
        anchors.centerIn: Overlay.overlay
        width: 380
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }
        onAboutToShow: {
            nameField.text = renaming ? backend.profile : ""
            nameField.selectAll()
            nameField.forceActiveFocus()
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            TextField {
                id: nameField
                objectName: "nameField"
                Layout.fillWidth: true
                maximumLength: 24
                placeholderText: naming.renaming ? qsTr("New name") : qsTr("Name, such as the game")
                onAccepted: naming.accept()
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Choice {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("Cancel")
                    onClicked: naming.close()
                }
                Choice {
                    objectName: "acceptName"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    enabled: naming.valid
                    opacity: enabled ? 1 : 0.5
                    chosen: true
                    text: naming.renaming ? qsTr("Rename") : qsTr("Create")
                    onClicked: naming.accept()
                }
            }
        }
    }

    Popup {
        id: removing
        objectName: "removing"
        anchors.centerIn: Overlay.overlay
        width: 380
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: qsTr("Remove the profile “%1”? This can't be undone.").arg(backend.profile)
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Choice {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    chosen: true
                    text: qsTr("Keep")
                    onClicked: removing.close()
                }
                Choice {
                    objectName: "confirmRemove"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("Remove")
                    onClicked: { backend.removeProfile(); removing.close() }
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
                    { keys: "U", action: qsTr("Switch between Xbox pad and original, with a cable") },
                    { keys: "Ctrl+Z", action: qsTr("Undo") },
                    { keys: "Ctrl+Shift+Z", action: qsTr("Redo") },
                    { keys: "1 – 9", action: qsTr("Use a profile") },
                    { keys: "N", action: qsTr("New profile, from this one") },
                    { keys: "F2", action: qsTr("Rename the profile") },
                    { keys: "Delete", action: qsTr("Remove the profile") },
                    { keys: "T", action: qsTr("Try the rumble") },
                    { keys: "C + ↑", action: qsTr("Hold C on the controller: Xbox to the front, full screen") },
                    { keys: "C + ↓", action: qsTr("Hold C on the controller: leave full screen") },
                    { keys: "C + ← →", action: qsTr("Hold C on the controller: Xbox to the other screen") },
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
