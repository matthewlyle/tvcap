import AppKit

final class MacrosPanel: NSViewController {
  weak var app: AppDelegate?

  init(app: AppDelegate) {
    self.app = app
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func loadView() { view = NSView() }

  func rebuild() {
    guard let app else { return }
    view.subviews.forEach { $0.removeFromSuperview() }

    var shortcutRows: [NSView] = loadShortcuts().enumerated().map { index, shortcut in
      let look = ShortcutLook(shortcut)
      let row = ListRow(icon: nil, title: look.title, subtitle: look.kind,
                        accessory: shortcut.key.map { Keycap("⌃\($0)") }, target: app, action: #selector(AppDelegate.openShortcut(_:)))
      row.tag = index
      return row
    }
    if shortcutRows.isEmpty { shortcutRows = [note("Add apps and deep links to open in one click.")] }

    var macroRows: [NSView] = []
    let recording = app.macros.recording != nil
    macroRows.append(ListRow(icon: IconTile(recording ? "stop.fill" : "record.circle", tint: .systemRed),
                             title: recording ? "Stop Recording" : "Record Macro",
                             subtitle: recording ? "Press keys, then stop" : nil,
                             accessory: Keycap("⇧⌘M"), target: app, action: #selector(AppDelegate.toggleMacroRecording)))
    if app.macros.isPlaying {
      macroRows.append(ListRow(icon: IconTile("stop.fill", tint: Ink.primary), title: "Stop Playing",
                               accessory: Keycap("⌘."), target: app, action: #selector(AppDelegate.stopMacro)))
    }
    let names = app.macros.names
    for name in names {
      let row = ListRow(icon: IconTile("play.fill", tint: accent), title: name, subtitle: macroSummary(name, app: app),
                        target: app, action: #selector(AppDelegate.playMacro(_:)))
      row.identifier = NSUserInterfaceItemIdentifier(name)
      row.menu = macroMenu(name)
      macroRows.append(row)
    }
    if names.isEmpty { macroRows.append(note("Record a run of presses once, then replay it any time.")) }

    let page = sidebarPage([
      (groupHeader("Shortcuts", accessories: [headerButton("square.and.pencil", "Edit shortcuts", target: app, action: #selector(AppDelegate.editShortcuts))]),
       Card(shortcutRows)),
      (groupHeader("Macros", accessories: [MenuButton(symbol: "ellipsis.circle", tip: "Macro options", menu: optionsMenu(app))]),
       Card(macroRows)),
    ])
    page.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(page)
    NSLayoutConstraint.activate([
      page.leadingAnchor.constraint(equalTo: view.leadingAnchor), page.topAnchor.constraint(equalTo: view.topAnchor),
      page.bottomAnchor.constraint(equalTo: view.bottomAnchor), page.widthAnchor.constraint(equalToConstant: Sidebar.width),
      view.trailingAnchor.constraint(equalTo: page.trailingAnchor),
    ])
  }

  private func macroSummary(_ name: String, app: AppDelegate) -> String {
    guard let macro = app.macros.load(name) else { return "Can’t read the file" }
    let presses = macro.steps.filter { $0.action != "up" }.count
    var parts = ["\(presses) \(presses == 1 ? "press" : "presses")"]
    if let last = macro.steps.last?.t, last >= 1 { parts.append("\(Int(last.rounded())) s") }
    if macro.link != nil {
      parts.append("from a link")
    } else if let id = macro.app {
      parts.append("in \(app.installedApps?.first { $0.id == id }?.name ?? id.split(separator: ".").last.map(String.init) ?? id)")
    }
    return parts.joined(separator: " · ")
  }

  private func optionsMenu(_ app: AppDelegate) -> NSMenu {
    let menu = NSMenu()
    let tighten = NSMenuItem(title: "Tighten Timing", action: #selector(AppDelegate.toggleTightTiming), keyEquivalent: "")
    tighten.state = app.macros.tightensTiming ? .on : .off
    tighten.toolTip = "Play presses as fast as the TV keeps up, not at the recorded pace."
    let folder = NSMenuItem(title: "Open Macros Folder", action: #selector(AppDelegate.openMacros), keyEquivalent: "")
    for item in [tighten, .separator(), folder] {
      item.target = app
      menu.addItem(item)
    }
    return menu
  }

  private func note(_ text: String) -> NSView {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: 12)
    label.textColor = Ink.secondary
    label.preferredMaxLayoutWidth = 236
    return cardRow([label])
  }

  private func macroMenu(_ name: String) -> NSMenu {
    let menu = NSMenu()
    let reveal = NSMenuItem(title: "Show File", action: #selector(AppDelegate.revealMacro(_:)), keyEquivalent: "")
    let delete = NSMenuItem(title: "Delete", action: #selector(AppDelegate.deleteMacro(_:)), keyEquivalent: "")
    for item in [reveal, delete] {
      item.target = app
      item.representedObject = name
      menu.addItem(item)
    }
    return menu
  }
}
