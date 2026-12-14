import AppKit
import AVFoundation

// MARK: - The window: picture, sidebar and feedback

extension AppDelegate {
  func buildWindow(_ capture: Capture) {
    let preview = PreviewView()
    preview.onButton = { [weak self] down, key in self?.button(down, key) }
    preview.onTap = { [weak self] key in
      self?.macros.note("tap", key)
      self?.press(key)
      self?.showEcho(key, held: false)
    }
    preview.onMouseMoved = { [weak self] in self?.mouseMoved() }
    preview.onHelp = { [weak self] in self?.toggleHelp() }
    preview.onSwipe = { [weak self] dx, dy, duration in self?.swipe(dx, dy, duration: duration) }
    preview.onDoubleClick = { [weak self] in if self?.floatSavedFrame != nil { self?.toggleFloat() } }
    preview.overlay.onChange = { [weak self] in self?.updateInspector() }
    preview.video.smoothsMotion = Prefs.smoothsMotion
    capture.frameSink = { [weak video = preview.video] buffer, pts in video?.show(buffer, pts: pts) }
    self.preview = preview

    let echoText = label("", size: 15, weight: .semibold, color: .labelColor)
    echoLabel = echoText
    let echo = glass(echoText, radius: 18, padding: NSEdgeInsets(top: 7, left: 16, bottom: 7, right: 16))
    echo.alphaValue = 0
    self.echo = echo

    let lines = [
      ("←  ↑  ↓  →", "Move"), ("⏎", "Select (hold for a long press)"), ("esc", "Back"),
      ("space", "Play/Pause"), ("h", "Home"), ("[  ]", "Skip back / ahead"),
      ("⌘S", "Screenshot"), ("⌘R", "Record"), ("⌘E", "Edit the last capture"),
      ("⇧⌘P", "All commands"), ("?", "Hide this"),
    ]
    let grid = NSGridView(views: lines.map { [label($0.0, size: 13, weight: .semibold, color: .labelColor), label($0.1, size: 13, weight: .regular, color: .secondaryLabelColor)] })
    grid.columnSpacing = 18
    grid.rowSpacing = 8
    grid.column(at: 0).xPlacement = .trailing
    let help = glass(grid, radius: 22, padding: NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24))
    help.alphaValue = 0
    self.help = help

    let stage = NSView()
    stage.wantsLayer = true
    stage.layer?.backgroundColor = NSColor.black.cgColor
    self.stage = stage
    pin(preview, in: stage)
    connecting.title.stringValue = "Connecting to \(capture.name)…"
    pill.fillMenu = { [weak self] menu in self?.fillSourceMenu(menu) }
    connecting.wake.target = self
    connecting.wake.action = #selector(wakeTV)
    connecting.isHidden = capture.hasFrame
    pin(connecting, in: stage)
    for view in [echo, help, toast] as [NSView] {
      view.translatesAutoresizingMaskIntoConstraints = false
      stage.addSubview(view)
    }
    NSLayoutConstraint.activate([
      echo.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
      echo.topAnchor.constraint(equalTo: stage.topAnchor, constant: 16),
      help.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
      help.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
      toast.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
      toast.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -18),
    ])

    let sidebar = Sidebar(app: self)
    sidebar.remote.onButton = { [weak self] down, key in self?.button(down, key) }
    sidebar.remote.onScroll = { [weak self] event in self?.preview?.scrollWheel(with: event) }
    sidebar.inspect.safeArea.target = self
    sidebar.inspect.safeArea.action = #selector(toggleSafeArea)
    self.sidebar = sidebar

    let extended = NSBackgroundExtensionView()
    extended.contentView = stage
    let stageController = NSViewController()
    stageController.view = extended
    let sidebarController = NSViewController()
    sidebarController.view = sidebar
    let split = NSSplitViewController()
    let stageItem = NSSplitViewItem(viewController: stageController)
    stageItem.automaticallyAdjustsSafeAreaInsets = true
    stageItem.titlebarSeparatorStyle = .none
    let inspector = NSSplitViewItem(inspectorWithViewController: sidebarController)
    inspector.minimumThickness = Sidebar.width
    inspector.maximumThickness = Sidebar.width
    inspector.canCollapse = true
    inspector.titlebarSeparatorStyle = .none
    inspector.isCollapsed = !Prefs.showsSidebar
    split.addSplitViewItem(stageItem)
    split.addSplitViewItem(inspector)
    inspectorItem = inspector

    let toolbar = NSToolbar(identifier: "TVCapToolbar")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = false

    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
      styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    w.title = capture.name
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.titlebarSeparatorStyle = .none
    w.contentViewController = split
    w.toolbar = toolbar
    w.toolbarStyle = .unified
    w.appearance = NSAppearance(named: .darkAqua)
    w.backgroundColor = .black
    w.minSize = NSSize(width: 640, height: 400)
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.setFrameAutosaveName("TVCapWindow4")
    if !w.setFrameUsingName("TVCapWindow4") {
      w.setContentSize(NSSize(width: 1100 + (Prefs.showsSidebar ? Sidebar.width : 0), height: 700))
      w.center()
    }
    w.makeFirstResponder(preview)
    window = w
    fitToStage()
  }

  func label(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
    textLabel(text, size: size, weight: weight, color: color)
  }

  func animate(_ view: NSView, show: Bool, duration: TimeInterval = 0.2) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      view.animator().alphaValue = show ? 1 : 0
    }
  }

  func showEcho(_ key: String, held: Bool) {
    guard let echo, let echoLabel else { return }
    let onRemote: Set<String> = ["up", "down", "left", "right", "select", "menu", "home", "play_pause", "volume_up", "volume_down"]
    if sidebarShown, sidebar?.tab == .remote, onRemote.contains(key) { return }
    echoHideWork?.cancel()
    echoLabel.stringValue = keyLabels[key] ?? key
    echo.alphaValue = 1
    guard !held else { return }
    let work = DispatchWorkItem { [weak self] in self?.animate(echo, show: false, duration: 0.3) }
    echoHideWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
  }

  func mouseMoved() { lastMouseMove = Date() }

  func autoHideCursor() {
    guard let window, window.isKeyWindow, playback == nil, let preview, Date().timeIntervalSince(lastMouseMove) > 2 else { return }
    let point = preview.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    if preview.bounds.contains(point) { NSCursor.setHiddenUntilMouseMoves(true) }
  }

  func flash(_ text: String, action: String? = nil, _ handler: (() -> Void)? = nil) {
    guard window?.isVisible == true else { return log(text) }
    toast.show(text, action: action, handler)
  }

  func flash(_ text: String, actions: [Toast.Action]) {
    guard window?.isVisible == true else { return log(text) }
    toast.show(text, actions: actions)
  }

  func flashSavedVideo(_ text: String, _ url: URL) {
    flash(text, actions: [("Edit…", { [weak self] in self?.openEditor(url) }), ("Scrub", { [weak self] in self?.showPlayback(url) })])
  }

  func refresh() {
    guard let capture else { return }
    let recording = capture.recordingStarted.map { Date().timeIntervalSince($0) }
    statusItem.button?.image = NSImage(systemSymbolName: recording == nil ? "appletv" : "record.circle", accessibilityDescription: "TVCap")
    statusItem.button?.contentTintColor = recording == nil ? nil : .systemRed
    let clock = recording.map { String(format: "%d:%02d", Int($0) / 60, Int($0) % 60) }
    if let recordControl {
      recordControl.caption.stringValue = clock ?? ""
      recordControl.caption.isHidden = clock == nil
      recordControl.toolTip = clock == nil ? "Record (⌘R)" : "Stop recording (⌘R)"
      if wasRecording != (clock != nil) {
        wasRecording = clock != nil
        recordControl.set(symbol: wasRecording ? "stop.circle.fill" : "record.circle", tint: .systemRed)
        recordControl.pulse(wasRecording)
      }
    }
    let fps = capture.recentFPS
    let delay = preview?.video.displayLatency?.median
    let numbers = "\(fps) fps" + (delay.map { String(format: " · %.0f ms screen delay", $0) } ?? "")
    watchForSleep(capture, fps: fps)
    if let simulator = capture.simulator, !simulatorIsRunning(simulator) {
      pill.set("\(capture.name) · Shut down", color: .systemGray, tip: "This simulator is no longer running. Choose another source from TVCap › Source.")
    } else if tvAsleep {
      pill.set("\(capture.name) · Asleep", color: .systemGray, tip: "The TV is asleep. The picture comes back when it wakes.")
    } else if !capture.hasFrame {
      pill.set("\(capture.name) · No picture", color: .systemGray, tip: "Waiting for the TV: it may be asleep.")
      if Date().timeIntervalSince(connectStarted) > 4 { connecting.showWaiting(for: capture.name) }
    } else if let clock {
      pill.set("\(capture.name) · Recording \(clock)", color: .systemRed, tip: numbers)
    } else {
      pill.set("\(capture.name) · " + (fps == 0 ? "Live · still" : "Live"), color: fps == 0 ? .systemGray : .systemGreen, tip: fps == 0 ? "The screen is still: AirPlay sends frames only when it changes." : numbers)
    }
    if !connecting.isHidden, connecting.alphaValue > 0.99, capture.hasFrame, !tvAsleep {
      NSAnimationContext.runAnimationGroup({ context in context.duration = 0.3; self.connecting.animator().alphaValue = 0 },
                                          completionHandler: { [connecting] in connecting.isHidden = true; connecting.alphaValue = 1; connecting.reset() })
    }
    updateInspector()
  }

  func updateInspector() {
    guard let sidebar, sidebarShown, sidebar.tab == .inspect, let preview, let capture else { return }
    sidebar.inspect.update(
      safeAreaOn: preview.overlay.showsSafeArea, source: capture.name, fps: capture.recentFPS,
      delay: preview.video.displayLatency?.median, height: capture.frameHeight)
  }

  // MARK: Sidebar and stage

  func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
    guard floatSavedFrame == nil, playback == nil else { return frameSize }
    let chrome = sender.frame.height - sender.contentLayoutRect.height
    let side = sidebarShown ? Sidebar.width : 0
    let width = max(frameSize.width, side > 0 ? 1000 + side : 560)
    let height = (width - side) * 9 / 16 + chrome
    return NSSize(width: width, height: height.rounded())
  }

  func fitToStage() {
    guard let window else { return }
    let size = windowWillResize(window, to: window.frame.size)
    var frame = window.frame
    frame.origin.y += frame.height - size.height
    frame.size = size
    window.setFrame(frame, display: true)
  }

  func setSidebar(shown: Bool) {
    guard let inspectorItem, let window, sidebarShown != shown else { return }
    Prefs.showsSidebar = shown
    var frame = window.frame
    frame.size.width += (shown ? 1 : -1) * Sidebar.width
    if shown, let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX { frame.origin.x = max(screen.minX, screen.maxX - frame.width) }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.25
      context.allowsImplicitAnimation = true
      if !window.styleMask.contains(.fullScreen) { window.animator().setFrame(frame, display: true) }
      inspectorItem.animator().isCollapsed = !shown
    }
    refresh()
  }

  @objc func toggleSidebar() { setSidebar(shown: !sidebarShown) }

  func showTab(_ tab: Sidebar.Tab) {
    guard let sidebar else { return }
    if sidebarShown, sidebar.tab == tab { return setSidebar(shown: false) }
    sidebar.select(tab)
    setSidebar(shown: true)
    if tab == .macros, installedApps == nil { loadApps { [weak self] in self?.refreshMacrosPanel() } }
    refresh()
  }

  @objc func toggleRemote() { showTab(.remote) }
  @objc func toggleMacrosPanel(_ sender: Any?) { showTab(.macros) }
  @objc func toggleInspector() { showTab(.inspect) }

  func showPlayback(_ url: URL, playing: Bool = true) {
    guard let stage, let preview else { return }
    closePlayback()
    if window?.isVisible != true { showWindow() }
    let view = PlaybackView(url: url, onLive: { [weak self] in self?.closePlayback() }, onEdit: { [weak self] in self?.openEditor(url) })
    view.translatesAutoresizingMaskIntoConstraints = false
    stage.addSubview(view, positioned: .below, relativeTo: echo)
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo: stage.leadingAnchor), view.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
      view.topAnchor.constraint(equalTo: stage.topAnchor), view.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
    ])
    preview.isHidden = true
    preview.video.isIdle = true
    preview.releaseAll()
    playback = view
    window?.makeFirstResponder(view)
    if playing { view.play() }
  }

  @objc func closePlayback() {
    guard let playback else { return }
    playback.stop()
    playback.removeFromSuperview()
    self.playback = nil
    preview?.isHidden = false
    preview?.video.isIdle = window?.isVisible != true
    window?.makeFirstResponder(preview)
  }

  func windowDidResignKey(_ notification: Notification) {
    preview?.releaseAll()
    sidebar?.remote.release()
  }

  func windowWillClose(_ notification: Notification) {
    guard (notification.object as? NSWindow) === window else { return }
    closePlayback()
    preview?.video.isIdle = true
    preview?.releaseAll()
    sidebar?.remote.release()
    lastActivity = Date()
    DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showWindow()
    return false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    quit()
    return .terminateCancel
  }
}
