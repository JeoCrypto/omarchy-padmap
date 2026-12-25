import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Padmap in the bar: is the controller there, how full is it, and the settings
// changed most often. bin/padmap-ctl talks to the controller service and prints
// a line on every change, so nothing here polls. The padmap window does the rest.
//
// Optional setting in the widget's shell.json entry:
//   "showBattery": false   keep the battery level out of the bar
Panel {
  id: root
  moduleName: "io.github.jeocrypto.padmap"
  ipcTarget: "io.github.jeocrypto.padmap"
  manageIpc: false

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    // For a key: go to the next profile.
    function nextProfile(): void { root.send(["next"]) }
  }
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string folder: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property bool showBattery: String(setting("showBattery", true)) !== "false"
  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color bg: bar ? bar.background : Commons.Color.background
  readonly property string iconFont: bar ? bar.fontFamily : "sans-serif"

  property var status: ({ running: false, denied: false, connected: false, wired: false, battery: null,
                          profile: "", profiles: [], faces: "", rumble: 0 })
  readonly property bool batteryKnown: status.connected && status.battery !== null
  readonly property bool batteryLow: batteryKnown && status.battery <= 10
  readonly property string connection: status.denied ? strings.t("denied")
    : !status.running ? strings.t("setup")
    : !status.connected ? strings.t("waiting")
    : strings.t(status.wired ? "cable" : "bluetooth")

  function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function glyph(code) { return String.fromCodePoint(code) }
  function send(command) { if (watcher.running) watcher.write(JSON.stringify(command) + "\n") }

  // Take only the fields the panel knows, in the types it expects.
  function take(line) {
    try {
      const raw = JSON.parse(line)
      root.status = {
        running: raw.running === true, denied: raw.denied === true,
        connected: raw.connected === true, wired: raw.wired === true,
        battery: typeof raw.battery === "number" ? Math.max(0, Math.min(100, raw.battery)) : null,
        profile: String(raw.profile || "").slice(0, 24),
        profiles: Array.isArray(raw.profiles) ? raw.profiles.slice(0, 12).map(name => String(name).slice(0, 24)) : [],
        faces: raw.faces === "letter" || raw.faces === "position" ? raw.faces : "",
        rumble: typeof raw.rumble === "number" ? Math.max(0, Math.min(100, raw.rumble)) : 0
      }
    } catch (e) {}
  }

  Process {
    id: watcher
    running: true
    stdinEnabled: true
    command: ["/usr/bin/python3", "-I", root.folder + "/bin/padmap-ctl", "watch"]
    stdout: SplitParser { onRead: function(line) { root.take(line) } }
    onExited: again.start()
  }
  // Only after the helper failed, and slowly, so a broken one can't spin.
  Timer { id: again; interval: 10000; onTriggered: watcher.running = true }

  // Dragging sends at most ten changes a second, and always the last one.
  Timer { id: rumbleSoon; property int value: 0; interval: 100; onTriggered: root.send(["rumble", value]) }

  // ---- Bar button ----
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph(0xF0297)   // gamepad
    labelText: root.showBattery && root.batteryKnown ? root.status.battery + "%" : ""
    dimmed: !root.status.connected
    active: root.batteryLow
    tooltipText: root.status.connected ? strings.t("title") : root.connection
    onPressed: function(b) { root.toggle() }
  }

  // ---- Panel ----
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(336))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        Card {
          width: parent.width
          implicitHeight: Math.max(Style.space(56), state.implicitHeight + Style.space(20))

          Rectangle {
            id: disc
            x: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(32)
            height: width
            radius: width / 2
            color: root.status.connected ? Commons.Color.accent : root.tint(root.fg, 0.12)
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.glyph(0xF0297)
              color: root.status.connected ? root.bg : root.fg
              font.family: root.iconFont
              font.pixelSize: Style.font.title + 2
            }
          }
          Column {
            id: state
            anchors.left: disc.right
            anchors.leftMargin: Style.space(10)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Label { width: parent.width; text: strings.t("title"); strong: true }
            Label { width: parent.width; text: root.connection; wrapMode: Text.Wrap; visible: root.status.running || root.status.denied }
            Label {
              width: parent.width
              visible: root.batteryKnown
              text: strings.t("battery").arg(Commons.I18n.formatNumber(root.status.battery || 0))
              color: root.batteryLow ? Commons.Color.urgent : root.tint(root.fg, 0.6)
            }
          }
        }

        Label {
          visible: !root.status.running && !root.status.denied
          width: parent.width
          text: strings.t("setup-hint")
          wrapMode: Text.Wrap
        }

        Card {
          visible: root.status.running
          width: parent.width
          implicitHeight: settings.implicitHeight + Style.space(20)

          Column {
            id: settings
            x: Style.space(12)
            y: Style.space(10)
            width: parent.width - Style.space(24)
            spacing: Style.space(8)

            Label { width: parent.width; text: strings.t("profile"); strong: true }
            Flow {
              width: parent.width
              spacing: Style.space(6)
              Repeater {
                model: root.status.profiles
                Segment {
                  required property string modelData
                  width: Math.min(parent.width, Math.max(Style.space(56), implicitWidth))
                  text: modelData
                  current: root.status.profile === modelData
                  onActivated: root.send(["profile", modelData])
                }
              }
            }

            Label { width: parent.width; text: strings.t("faces"); strong: true }
            Row {
              width: parent.width
              spacing: Style.space(6)
              Repeater {
                model: ["letter", "position"]
                Segment {
                  required property string modelData
                  width: (parent.width - parent.spacing) / 2
                  text: strings.t(modelData)
                  current: root.status.faces === modelData
                  onActivated: root.send(["faces", modelData])
                }
              }
            }

            Label { width: parent.width; text: strings.t("rumble"); strong: true }
            Row {
              width: parent.width
              spacing: Style.space(10)
              PanelSlider {
                width: parent.width - parent.spacing - tryIt.width
                bar: root.bar
                maximum: 100
                step: 10
                integer: true
                value: root.status.rumble
                onMoved: function(v) { rumbleSoon.value = Math.round(v); if (!rumbleSoon.running) rumbleSoon.start() }
              }
              Segment {
                id: tryIt
                width: Math.max(Style.space(64), implicitWidth)
                text: strings.t("try")
                enabled: root.status.connected
                opacity: enabled ? 1 : 0.5
                onActivated: root.send(["buzz"])
              }
            }
          }
        }

        Segment {
          visible: !root.status.denied
          width: parent.width
          height: Style.space(34)
          text: strings.t(root.status.running ? "edit" : "setup")
          current: true
          onActivated: {
            root.close()
            if (root.status.running)
              Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/padmap"])
            else
              Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation",
                                       "bash '" + root.folder.replace(/'/g, "'\\''") + "/setup'"])
          }
        }
      }
    }
  }

  // ---- Building blocks ----
  component Card: Rectangle {
    radius: Style.space(14)
    color: root.tint(root.fg, 0.06)
    border.width: 1
    border.color: root.tint(root.fg, 0.06)
  }

  component Label: Text {
    property bool strong: false
    textFormat: Text.PlainText
    color: strong ? root.fg : root.tint(root.fg, 0.6)
    font.pixelSize: strong ? Style.font.body : Style.font.bodySmall
    font.weight: strong ? Font.DemiBold : Font.Normal
    elide: Text.ElideRight
  }

  component Segment: Rectangle {
    id: segment
    property string text: ""
    property bool current: false
    signal activated()
    implicitWidth: caption.implicitWidth + Style.space(20)
    height: Style.space(28)
    radius: Style.space(8)
    color: current ? root.tint(root.fg, 0.9) : root.tint(root.fg, hover.hovered ? 0.14 : 0.07)
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Text {
      id: caption
      anchors.centerIn: parent
      width: Math.min(implicitWidth, segment.width - Style.space(12))
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: segment.text
      color: segment.current ? root.bg : root.fg
      font.pixelSize: Style.font.bodySmall
      font.weight: segment.current ? Font.DemiBold : Font.Normal
    }

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: segment.activated() }
  }
}
