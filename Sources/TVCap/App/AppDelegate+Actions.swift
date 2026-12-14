import AppKit

extension AppDelegate {

  // MARK: Overlays

  @objc func toggleSafeArea() {
    preview?.overlay.showsSafeArea.toggle()
    refresh()
  }

  // MARK: Typing and swiping

  @objc func pasteToTV() {
    guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return flash("Clipboard has no text") }
    typeOnTV(text) { _ in }
  }

  func typeOnTV(_ text: String, _ respond: @escaping (String) -> Void) {
    remote.send("text \(Data(text.utf8).base64EncodedString())") { [weak self] reply in
      self?.flash(reply.hasPrefix("ok") ? "Typed on the TV" : "No text field focused on the TV")
      respond(reply)
    }
  }

  func swipe(_ dx: CGFloat, _ dy: CGFloat, duration: Double, _ respond: @escaping (String) -> Void = { _ in }) {
    let ex = Int(500 + dx), ey = Int(500 + dy)
    let arrow = abs(dx) > abs(dy) ? (dx > 0 ? "→" : "←") : (dy > 0 ? "↓" : "↑")
    macros.note("swipe", "\(ex) \(ey) \(Int(duration * 1000))")
    showEcho("Swipe \(arrow)", held: false)
    remote.send("swipe 500 500 \(ex) \(ey) \(Int(duration * 1000))", respond)
  }

  // MARK: Apps

  func extrasMenuNeedsUpdate(_ menu: NSMenu) {
    if menu.title == "Open App" { fillAppsMenu(menu) }
    if menu.title == "Macros" { fillMacrosMenu(menu) }
    if menu.title == "Shortcuts" { fillShortcutsMenu(menu) }
  }

  func fillAppsMenu(_ menu: NSMenu) {
    guard let apps = installedApps else {
      menu.removeAllItems()
      menu.addItem(withTitle: "Loading…", action: nil, keyEquivalent: "")
      loadApps()
      return
    }
    menu.removeAllItems()
    for app in apps {
      let item = NSMenuItem(title: app.name, action: #selector(openApp(_:)), keyEquivalent: "")
      item.representedObject = app.id
      item.target = self
      menu.addItem(item)
    }
  }

  func loadApps(_ done: @escaping () -> Void = {}) {
    remote.send("apps") { [weak self] reply in
      guard reply.hasPrefix("ok "), let data = reply.dropFirst(3).data(using: .utf8),
        let list = try? JSONDecoder().decode([[String: String]].self, from: data) else { return done() }
      self?.installedApps = list.compactMap { entry in entry["id"].map { (id: $0, name: entry["name"] ?? $0) } }
      done()
    }
  }

  @objc func openApp(_ item: NSMenuItem) {
    guard let id = item.representedObject as? String else { return }
    remote.send("launch \(id)") { [weak self] reply in self?.flash(reply.hasPrefix("ok") ? "Opening \(item.title)" : reply) }
  }

  // MARK: Macros

  func fillMacrosMenu(_ menu: NSMenu) {
    menu.removeAllItems()
    let panel = NSMenuItem(title: "Show Macros and Shortcuts", action: #selector(toggleMacrosPanel(_:)), keyEquivalent: "")
    panel.target = self
    menu.addItem(panel)
    menu.addItem(.separator())
    let record = NSMenuItem(title: macros.recording == nil ? "Record Macro" : "Stop Recording Macro",
                            action: #selector(toggleMacroRecording), keyEquivalent: "m")
    record.keyEquivalentModifierMask = [.command, .shift]
    record.target = self
    menu.addItem(record)
    if macros.isPlaying {
      let stop = NSMenuItem(title: "Stop Playing", action: #selector(stopMacro), keyEquivalent: ".")
      stop.target = self
      menu.addItem(stop)
    }
    let tighten = NSMenuItem(title: "Tighten Timing", action: #selector(toggleTightTiming), keyEquivalent: "")
    tighten.target = self
    tighten.state = macros.tightensTiming ? .on : .off
    menu.addItem(tighten)
    let names = macros.names
    if !names.isEmpty { menu.addItem(.separator()) }
    for name in names {
      let item = NSMenuItem(title: name, action: #selector(playMacro(_:)), keyEquivalent: "")
      item.representedObject = name
      item.target = self
      menu.addItem(item)
    }
    menu.addItem(.separator())
    let folder = NSMenuItem(title: "Open Macros Folder", action: #selector(openMacros), keyEquivalent: "")
    folder.target = self
    menu.addItem(folder)
  }

  @objc func toggleMacroRecording() {
    if macros.recording == nil {
      macros.startRecording()
      flash("Recording a macro: press keys, then ⇧⌘M")
      return
    }
    guard let steps = macros.stopRecording(), !steps.isEmpty else { return flash("Macro had no presses") }
    loadApps { [weak self] in self?.askToSaveMacro(steps) }
  }

  private func askToSaveMacro(_ steps: [Macro.Step]) {
    let alert = NSAlert()
    alert.messageText = "Save Macro"
    alert.informativeText = "\(steps.filter { $0.action != "up" }.count) presses."
    let name = NSTextField(string: "")
    name.placeholderString = "Name"
    let app = NSPopUpButton()
    app.addItem(withTitle: "Start wherever the TV is")
    for entry in installedApps ?? [] {
      app.addItem(withTitle: "Start in \(entry.name)")
      app.lastItem?.representedObject = entry.id
    }
    let link = NSTextField(string: "")
    link.placeholderString = "or start from a deep link: myapp://item/42"
    let stack = NSStackView(views: [name, app, link])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.frame = NSRect(x: 0, y: 0, width: 300, height: 86)
    for field in [name, link] { field.widthAnchor.constraint(equalToConstant: 300).isActive = true }
    alert.accessoryView = stack
    alert.window.initialFirstResponder = name
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let title = name.stringValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "-")
    guard !title.isEmpty else { return flash("Macro not saved: no name") }
    do {
      let typed = link.stringValue.trimmingCharacters(in: .whitespaces)
      try macros.save(Macro(app: app.selectedItem?.representedObject as? String, link: typed.isEmpty ? nil : typed, steps: steps), as: title)
      flash("Saved macro “\(title)”")
      refreshMacrosPanel()
    } catch { flash("Macro not saved: \(error.localizedDescription)") }
  }

  @objc func playMacro(_ sender: Any?) {
    guard let name = (sender as? NSMenuItem)?.representedObject as? String ?? (sender as? NSButton)?.identifier?.rawValue else { return }
    runMacro(name) { _ in }
  }

  func runMacro(_ name: String, _ respond: @escaping (String) -> Void) {
    guard let macro = macros.load(name) else { return respond("error no macro named \(name)") }
    flash("Playing “\(name)”")
    macros.play(macro, perform: { [weak self] step in
      guard let self else { return }
      switch step.action {
      case "down", "up": button(step.action == "down", step.key)
      case "swipe":
        let n = step.key.split(separator: " ").compactMap { Int($0) }
        if n.count == 3 { remote.send("swipe 500 500 \(n[0]) \(n[1]) \(n[2])") { _ in } }
      default:
        press(step.key)
        showEcho(step.key, held: false)
      }
    }, launch: { [weak self] app in self?.remote.send("launch \(app)") { _ in } },
    done: { [weak self] finished in
      if finished { self?.flash("Finished “\(name)”") }
      respond(finished ? "ok" : "error stopped before it finished")
    })
  }

  @objc func stopMacro() {
    macros.stop()
    flash("Macro stopped")
  }

  @objc func toggleTightTiming() { macros.tightensTiming.toggle() }

  @objc func openMacros() {
    try? FileManager.default.createDirectory(at: Paths.macros, withIntermediateDirectories: true)
    NSWorkspace.shared.open(Paths.macros)
  }

  // MARK: Float

  @objc func toggleFloat() {
    guard let window else { return }
    if let saved = floatSavedFrame {
      floatSavedFrame = nil
      window.level = .normal
      window.collectionBehavior = []
      window.toolbar?.isVisible = true
      inspectorItem?.isCollapsed = !Prefs.showsSidebar
      window.setFrame(saved, display: true, animate: true)
      return
    }
    floatSavedFrame = window.frame
    sidebar?.remote.release()
    inspectorItem?.isCollapsed = true
    window.toolbar?.isVisible = false
    window.titlebarAppearsTransparent = true
    let screen = (window.screen ?? NSScreen.main!).visibleFrame
    let chrome = window.frame.height - (window.contentView?.frame.height ?? 0)
    let size = NSSize(width: 480, height: 270 + chrome)
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.setFrame(NSRect(x: screen.maxX - size.width - 16, y: screen.minY + 16, width: size.width, height: size.height), display: true, animate: true)
  }

}

extension AppDelegate {
  @objc func slowMotionLast() {
    guard let lastMovie else { return flash("Make a recording first") }
    showPlayback(lastMovie)
  }

  @objc func openSlowMotion() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.movie]
    panel.directoryURL = Paths.captures
    guard panel.runModal() == .OK, let url = panel.url else { return }
    showPlayback(url)
  }
}

extension AppDelegate {
  func shutter() {
    shotControl?.bounce()
    let sound = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif")
    NSSound(contentsOf: sound, byReference: true)?.play()
    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    guard let preview, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    let flash = NSView(frame: preview.bounds)
    flash.wantsLayer = true
    flash.layer?.backgroundColor = NSColor.white.cgColor
    flash.alphaValue = 0.7
    flash.autoresizingMask = [.width, .height]
    preview.addSubview(flash)
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = 0.35
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      flash.animator().alphaValue = 0
    }, completionHandler: { flash.removeFromSuperview() })
  }
}
