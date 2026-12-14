import AppKit

// MARK: - Menus

extension AppDelegate {
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    let tab = sidebarShown ? sidebar?.tab : nil
    if item.action == #selector(toggleSidebar) { item.title = sidebarShown ? "Hide Sidebar" : "Show Sidebar" }
    if item.action == #selector(toggleRemote) { item.state = tab == .remote ? .on : .off }
    if item.action == #selector(toggleMacrosPanel(_:)) { item.state = tab == .macros ? .on : .off }
    if item.action == #selector(toggleInspector) { item.state = tab == .inspect ? .on : .off }
    if item.action == #selector(closePlayback) { return playback != nil }
    if item.action == #selector(showSettings) || item.action == #selector(editScreenshot) { return true }
    if item.action == #selector(toggleSafeArea) { item.state = preview?.overlay.showsSafeArea == true ? .on : .off }
    if item.action == #selector(toggleFloat) { item.state = floatSavedFrame != nil ? .on : .off }
    if item.action == #selector(toggleSmoothMotion) { item.state = preview?.video.smoothsMotion == true ? .on : .off }
    if item.action == #selector(toggleRecording) {
      item.title = capture?.recordingURL == nil ? "Start Recording" : "Stop Recording"
    }
    return capture != nil || item.action == #selector(quit)
  }

  func buildMainMenu() {
    func item(_ title: String, _ action: Selector?, _ key: String, target: AnyObject? = nil) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
      item.target = target
      return item
    }
    func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
      let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      top.submenu = NSMenu(title: title)
      items.forEach { top.submenu!.addItem($0) }
      return top
    }
    let main = NSMenu()
    main.addItem(menu("TVCap", [
      item("About TVCap", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), .separator(),
      item("Settings…", #selector(showSettings), ",", target: self),
      { let i = menu("Source", []); i.submenu?.delegate = self; return i }(), .separator(),
      item("Pair Remote…", #selector(showPairing), "", target: self),
      item("Install Command Line Tool…", #selector(installCommandLineTool), "", target: self), .separator(),
      item("Hide TVCap", #selector(NSApplication.hide(_:)), "h"), .separator(),
      item("Quit TVCap", #selector(quit), "q", target: self),
    ]))
    main.addItem(menu("File", [
      item("Screenshot", #selector(takeScreenshot), "s", target: self),
      item("Edit Last Capture", #selector(editLastScreenshot), "e", target: self),
      item("Edit Capture…", #selector(editScreenshot), "", target: self),
      item("Start Recording", #selector(toggleRecording), "r", target: self),
      item("Scrub Last Recording", #selector(slowMotionLast), "y", target: self),
      { let i = item("Back to Live", #selector(closePlayback), "l", target: self); i.keyEquivalentModifierMask = [.command, .shift]; return i }(),
      { let i = item("Scrub a Video…", #selector(openSlowMotion), "o", target: self); i.keyEquivalentModifierMask = [.command, .shift]; return i }(),
      item("Open Captures Folder", #selector(openCaptures), "o", target: self), .separator(),
      item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
    ]))
    main.addItem(menu("View", [
      { let i = item("Show Sidebar", #selector(toggleSidebar), "s", target: self); i.keyEquivalentModifierMask = [.command, .control]; return i }(),
      item("Remote", #selector(toggleRemote), "k", target: self),
      item("Macros and Shortcuts", #selector(toggleMacrosPanel(_:)), "l", target: self),
      item("Inspector", #selector(toggleInspector), "i", target: self),
      .separator(),
      { let i = item("All Commands…", #selector(showPalette), "p", target: self); i.keyEquivalentModifierMask = [.command, .shift]; return i }(),
      item("Show Keys", #selector(toggleHelp), "/", target: self),
      .separator(),
      item("Show Safe Area", #selector(toggleSafeArea), "1", target: self),
      .separator(),
      item("Float on Top", #selector(toggleFloat), "f", target: self),
      item("Smooth Motion", #selector(toggleSmoothMotion), "", target: self),
    ]))
    main.addItem(menu("Edit", [item("Paste on TV", #selector(pasteToTV), "v", target: self)]))
    let tv = menu("TV", [])
    let apps = NSMenuItem(title: "Open App", action: nil, keyEquivalent: "")
    apps.submenu = NSMenu(title: "Open App")
    apps.submenu?.delegate = self
    tv.submenu?.addItem(apps)
    main.addItem(tv)
    let macroMenu = menu("Macros", [])
    macroMenu.submenu?.delegate = self
    // Key equivalents don't work until the menu has items.
    fillMacrosMenu(macroMenu.submenu!)
    main.addItem(macroMenu)
    let shortcutsMenu = menu("Shortcuts", [])
    shortcutsMenu.submenu?.delegate = self
    fillShortcutsMenu(shortcutsMenu.submenu!)
    main.addItem(shortcutsMenu)
    let window = menu("Window", [
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
      item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
    ])
    NSApp.windowsMenu = window.submenu
    main.addItem(window)
    NSApp.mainMenu = main
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    if ["Open App", "Macros", "Shortcuts"].contains(menu.title) { return extrasMenuNeedsUpdate(menu) }
    if menu.title == "Source" { return fillSourceMenu(menu) }
    menu.removeAllItems()
    let recording = capture?.recordingURL != nil
    let title = capture.map { "\($0.name) · \($0.recentFPS) fps" } ?? "Connecting to \(Source.deviceName)…"
    menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
    menu.addItem(.separator())
    for (name, action, key) in [
      ("Show Preview", #selector(showWindow), "p"),
      ("Screenshot", #selector(takeScreenshot), "s"),
      (recording ? "Stop Recording" : "Start Recording", #selector(toggleRecording), "r"),
      ("Open Captures Folder", #selector(openCaptures), "o"),
    ] {
      let item = NSMenuItem(title: name, action: action, keyEquivalent: key)
      item.target = self
      item.isEnabled = capture != nil
      menu.addItem(item)
    }
    let sources = NSMenuItem(title: "Source", action: nil, keyEquivalent: "")
    sources.submenu = NSMenu(title: "Source")
    sources.submenu?.delegate = self
    menu.addItem(sources)
    menu.addItem(.separator())
    let quitItem = NSMenuItem(title: "Quit TVCap", action: #selector(quit), keyEquivalent: "q")
    quitItem.target = self
    menu.addItem(quitItem)
  }
}
