import AppKit
import AVFoundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, NSMenuItemValidation {
  let remote = Remote()
  var capture: Capture?
  var lastSimulatorCheck = Date.distantPast
  var simulatorWasRunning = true
  var statusItem: NSStatusItem!
  var window: NSWindow?
  var preview: PreviewView?
  var stage: NSView?
  var sidebar: Sidebar?
  var inspectorItem: NSSplitViewItem?
  var sidebarShown: Bool { inspectorItem?.isCollapsed == false }
  var playback: PlaybackView?
  let pill = ConnectionPill()
  let toast = Toast()
  let connecting = ConnectingView()
  var recordControl: SymbolButton?
  var shotControl: SymbolButton?
  var wasRecording = false
  var setup: SetupWindow?
  var pairing: PairWindow?
  var checkedPairing = false
  var settingsWindow: SettingsWindow?
  var palette: CommandPalette?
  var lastShot: URL?
  var echo: NSView?
  var echoLabel: NSTextField?
  var help: NSView?
  var lastActivity = Date()
  var tvAsleep = false
  var stillSince: Date?
  var lastPowerCheck = Date.distantPast
  var lastMouseMove = Date()
  var connectStarted = Date()
  var tickTimer: Timer?
  var serverSource: DispatchSourceRead?
  var signalSources: [DispatchSourceSignal] = []
  var echoHideWork: DispatchWorkItem?
  let macros = Macros()
  let demo = WindowRecorder()
  var lastMovie: URL?
  var installedApps: [(id: String, name: String)]?
  var floatSavedFrame: NSRect?

  func applicationDidFinishLaunching(_ notification: Notification) {
    signal(SIGPIPE, SIG_IGN)
    buildMainMenu()
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.button?.image = NSImage(systemSymbolName: "appletv", accessibilityDescription: "TVCap")
    let menu = NSMenu()
    menu.delegate = self
    statusItem.menu = menu

    for sig in [SIGINT, SIGTERM] {
      signal(sig, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
      source.setEventHandler { [weak self] in self?.quit() }
      source.resume()
      signalSources.append(source)
    }

    if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
      AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { self.connect() } }
    } else {
      connect()
    }
  }

  // MARK: Connecting

  func connect() {
    guard Source.simulatorUDID != nil || AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return fail("capture access not granted") }
    connectStarted = Date()
    tickTimer?.invalidate()
    tickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
  }

  func tick() {
    let waited = Date().timeIntervalSince(connectStarted)
    guard let capture else {
      if let udid = Source.simulatorUDID {
        do { adopt(try Capture(simulator: udid)) } catch {
          log("simulator \(udid): \(error.localizedDescription)")
          guard Launch.option("--sim") == nil else { return fail("simulator \(udid): \(error.localizedDescription)") }
          Prefs.simulator = nil
          Source.simulatorUDID = nil
          connect()
        }
        return
      }
      if let device = AppleTV.devices().first(where: { $0.localizedName == Source.deviceName }) {
        do { adopt(try Capture(device: device)) } catch { fail("\(error)") }
      } else if !Source.isChosen, let first = AppleTV.devices().first {
        Source.deviceName = first.localizedName
        Prefs.deviceName = Source.deviceName
      } else if waited > 15 {
        fail("\(Source.deviceName) not found; available: \(AppleTV.devices().map(\.localizedName))")
      }
      return
    }
    if serverSource == nil {
      if capture.hasFrame {
        serve()
        if Launch.mode != "serve" { showWindow() }
      } else if Launch.mode != "serve", window == nil {
        showWindow()
      } else if waited > 3 {
        log("\(Source.deviceName) sent no picture yet; waiting")
        serve()
      }
      return
    }
    refresh()
    autoHideCursor()
    let windowOpen = window?.isVisible == true
    if Launch.mode == "serve", !windowOpen, capture.recordingURL == nil, Date().timeIntervalSince(lastActivity) > Launch.idleLimit { quit() }
  }

  func adopt(_ capture: Capture) {
    self.capture = capture
    capture.onRecordingChange = { [weak self] in self?.refresh() }
    remote.simulator = capture.simulator.map(SimulatorRemote.init)
    connectStarted = Date()
    guard window != nil, let preview else { return }
    capture.frameSink = { [weak video = preview.video] buffer, pts in video?.show(buffer, pts: pts) }
    preview.video.smoothsMotion = Prefs.smoothsMotion
    window?.title = capture.name
    remote.warm()
    checkPairing()
  }

  func fail(_ message: String) {
    log("ERROR: \(message)")
    guard Launch.mode != "serve" else { exit(2) }
    tickTimer?.invalidate()
    tickTimer = nil
    showSetup(problem: message)
  }
}
