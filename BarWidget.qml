import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Car screen status in the bar. It is a client of the carscreen daemon's control socket
// (libs/control/SPEC.md): it keeps the daemon's latest state for itself and the popup, and
// sends the popup's commands. With no daemon it says whether carscreen is not installed (the
// widget alone, from `omarchy plugin add`) or not running.
BarWidget {
  id: root
  moduleName: "io.github.xymbol.carscreen"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  readonly property var tr: strings

  readonly property string socketDir: (Quickshell.env("XDG_RUNTIME_DIR") || ("/run/user/" + Quickshell.env("UID"))) + "/carscreen"
  readonly property string socketPath: socketDir + "/control.sock"

  // The daemon's latest state (the spec's `state` event), or null while it is not running.
  property var snap: null
  property int nextId: 1
  // The last command the daemon refused, shown in the popup.
  property string lastError: ""

  // Whether carscreen itself is on this computer (its user service exists); checked at start,
  // when the socket goes away and when the popup opens without the daemon. True until known,
  // so a slow check never shows "not installed".
  property bool installed: true
  readonly property string projectUrl: "https://github.com/xymbol/carscreen"

  readonly property string sessionState: snap ? String(snap.session.state) : "down"
  // What the bar shows: the session state, with "off" split by the auto-connect switch.
  readonly property string carState: {
    if (!snap) return installed ? "down" : "missing"
    var s = sessionState
    if (s === "off") return snap.auto_connect ? "waiting" : "off"
    return (s in icons) ? s : "busy"
  }

  // Material Design Icons from the Nerd Font: md-car_off, md-car, md-car_connected.
  readonly property var icons: ({
    "missing": "\u{F0E1C}",
    "down": "\u{F0E1C}",
    "off": "\u{F0E1C}",
    "waiting": "\u{F010B}",
    "found": "\u{F010B}",
    "connecting": "\u{F010B}",
    "on_screen": "\u{F010D}",
    "borrowed": "\u{F010B}",
    "stopping": "\u{F010B}",
    "error": "\u{F0E1C}",
    "busy": "\u{F010B}"
  })

  function label(s) { return strings.t("state." + s) }

  function send(obj) {
    if (!control.connected) return false
    obj.id = root.nextId++
    control.write(JSON.stringify(obj) + "\n")
    control.flush()
    return true
  }

  function receive(line) {
    var msg = null
    try { msg = JSON.parse(line) } catch (e) { return }
    if (!msg || typeof msg !== "object") return
    if (msg.event === "state" && msg.session && Array.isArray(msg.cars)) {
      root.snap = msg
    } else if (msg.event === "reply" && msg.ok === false && msg.cmd !== "hello") {
      root.lastError = msg.error && typeof msg.error.message === "string" ? msg.error.message : ""
    } else if (msg.event === "reply" && msg.ok === true) {
      root.lastError = ""
    }
  }

  Socket {
    id: control
    path: root.socketPath
    parser: SplitParser { onRead: function(data) { root.receive(data) } }
    onConnectionStateChanged: {
      if (connected) {
        root.send({ cmd: "hello", client: "bar", role: "user" })
      } else {
        root.snap = null
      }
    }
  }

  // Turning carscreen on or off is its user service, enabled for every login or not. The
  // widget runs nothing else: carscreen's own commands, never anything as root.
  function turnOn() { if (root.bar) root.bar.run("systemctl --user enable --now carscreen.service") }
  function turnOff() { if (root.bar) root.bar.run("systemctl --user disable --now carscreen.service") }
  function openProject() { if (root.bar) root.bar.run("xdg-open " + root.projectUrl) }

  Process {
    id: installCheck
    command: ["systemctl", "--user", "cat", "carscreen.service"]
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: function(code) { root.installed = code === 0 }
  }
  function checkInstalled() { if (!installCheck.running) installCheck.running = true }
  Component.onCompleted: checkInstalled()

  // What this computer lacks for carscreen (carscreen-check, from the package), one line each;
  // checked when the popup opens while carscreen is off. Empty when nothing is missing or the
  // check is not there.
  property var problems: []
  function checkComputer() {
    checkInstalled()
    if (!computerCheck.running) computerCheck.running = true
  }
  Process {
    id: computerCheck
    command: ["carscreen-check", "--problems"]
    stdout: StdioCollector { id: checkOut }
    stderr: StdioCollector {}
    onExited: function(code) {
      root.problems = code === 1 ? checkOut.text.split("\n").filter(function(l) { return l !== "" }) : []
    }
  }

  // The daemon's socket comes and goes with it, so the widget watches the socket's folder and
  // connects when the socket appears, instead of trying on a timer: each failed try logs a
  // warning in the shell's journal. The folder is made first (0700, as the daemon makes it),
  // since a watch needs it to exist. Once the watch is up, a socket already there is tried.
  // setpriv stops the watch with the shell, which doesn't always stop its children.
  Process {
    id: socketWatch
    command: ["setpriv", "--pdeathsig", "TERM", "sh", "-c",
      'mkdir -p -m 700 "$1" && exec inotifywait -m -e create,delete,delete_self --format "%e|%f" "$1"',
      "carscreen-watch", root.socketDir]
    running: true
    property real startedAt: 0
    property int quickExits: 0
    onRunningChanged: if (running) startedAt = Date.now()
    stdout: SplitParser {
      onRead: function(line) {
        var fields = String(line).split("|")
        // inotifywait keeps running once its folder is gone, watching nothing.
        if (fields[0].indexOf("DELETE_SELF") !== -1) { socketWatch.running = false; return }
        if (fields[1] !== "control.sock") return
        if (fields[0].indexOf("CREATE") !== -1) root.connectSoon()
        else root.checkInstalled()
      }
    }
    // inotifywait reports on stderr when its watch is set up.
    stderr: SplitParser {
      onRead: function(line) { if (String(line).indexOf("Watches established") !== -1) socketCheck.running = true }
    }
    // A watch that stopped (its folder removed) starts again, making the folder again, later
    // each time it fails at once.
    onExited: {
      quickExits = Date.now() - startedAt < 1000 ? quickExits + 1 : 0
      watchRestart.interval = Math.min(60000, 1000 * Math.pow(2, quickExits))
      watchRestart.start()
    }
  }
  Timer { id: watchRestart; onTriggered: socketWatch.running = true }
  Process {
    id: socketCheck
    command: ["test", "-S", root.socketPath]
    onExited: function(code) { if (code === 0) root.connectSoon() }
  }

  // The socket file appears when the daemon binds it, a moment before it listens, so a new
  // socket gets a few tries a quarter second apart.
  property int connectTries: 0
  function connectSoon() { root.connectTries = 4; connectRetry.restart() }
  Timer {
    id: connectRetry
    interval: 250
    onTriggered: {
      if (control.connected || root.connectTries <= 0) return
      root.connectTries--
      control.connected = true
      restart()
    }
  }

  // The popup (Panel.qml), loaded once and handed the bar and this widget.
  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }
  function togglePanel() { if (panelLoader.item) panelLoader.item.toggle() }

  // Shape contract for the bar's popout routing.
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false
  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: { root.injectPanel(); Qt.callLater(root.injectPanel) }
  }

  IpcHandler {
    target: "io.github.xymbol.carscreen"
    function toggle(): void { root.togglePanel() }
    function open(): void { root.open() }
    function close(): void { root.close() }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icons[root.carState]
    active: root.carState === "error"
    dimmed: root.carState === "down" || root.carState === "off"
    tooltipText: strings.t("tooltip").arg(root.label(root.carState))
      + (root.snap && root.snap.session.detail ? "\n" + root.snap.session.detail : "")
    onPressed: function(b) { if (b === Qt.LeftButton) root.togglePanel() }
  }
}
