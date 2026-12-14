import AppKit

final class CommandPalette: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
  private struct Command { let title: String; let path: String; let key: String; let item: NSMenuItem }
  private let field = NSSearchField()
  private let table = NSTableView()
  private var all: [Command] = []
  private var shown: [Command] = []

  init() {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 380), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
               backing: .buffered, defer: false)
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isMovableByWindowBackground = true
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true
    appearance = NSAppearance(named: .darkAqua)
    level = .floating
    hidesOnDeactivate = true
    isReleasedWhenClosed = false

    field.placeholderString = "Type a command, shortcut or macro"
    field.font = .systemFont(ofSize: 17)
    field.focusRingType = .none
    field.isBordered = false
    field.drawsBackground = false
    field.delegate = self
    (field.cell as? NSSearchFieldCell)?.searchButtonCell = nil

    let column = NSTableColumn(identifier: .init("c"))
    table.addTableColumn(column)
    table.headerView = nil
    table.rowHeight = 32
    table.style = .plain
    table.backgroundColor = .clear
    table.intercellSpacing = NSSize(width: 0, height: 2)
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.doubleAction = #selector(runSelected)
    let scroll = NSScrollView()
    scroll.documentView = table
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true

    let effect = NSVisualEffectView()
    effect.material = .hudWindow
    effect.state = .active
    let line = NSBox()
    line.boxType = .separator
    let stack = NSStackView(views: [field, line, scroll])
    stack.orientation = .vertical
    stack.spacing = 8
    stack.edgeInsets = NSEdgeInsets(top: 18, left: 16, bottom: 10, right: 10)
    pin(stack, in: effect)
    contentView = effect
  }

  override var canBecomeKey: Bool { true }

  func open(over parent: NSWindow?) {
    all = []
    if let main = NSApp.mainMenu { collect(main, path: []) }
    field.stringValue = ""
    filter()
    if let parent {
      setFrameOrigin(NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.maxY - frame.height - 80))
    } else { center() }
    makeKeyAndOrderFront(nil)
    makeFirstResponder(field)
  }

  private func collect(_ menu: NSMenu, path: [String]) {
    menu.update()
    for item in menu.items where !item.isSeparatorItem && !item.isHidden {
      if let sub = item.submenu {
        sub.delegate?.menuNeedsUpdate?(sub)
        collect(sub, path: path.isEmpty && item.title == "TVCap" ? [] : path + [item.title])
      } else if item.action != nil, item.isEnabled, item.action != #selector(NSWindow.performClose(_:)) {
        all.append(Command(title: item.title, path: path.joined(separator: " › "), key: keyText(item), item: item))
      }
    }
  }

  private func keyText(_ item: NSMenuItem) -> String {
    guard !item.keyEquivalent.isEmpty else { return "" }
    let mask = item.keyEquivalentModifierMask
    var text = ""
    if mask.contains(.control) { text += "⌃" }
    if mask.contains(.option) { text += "⌥" }
    if mask.contains(.shift) || item.keyEquivalent != item.keyEquivalent.lowercased() { text += "⇧" }
    if mask.contains(.command) { text += "⌘" }
    return text + item.keyEquivalent.uppercased()
  }

  private func filter() {
    let words = field.stringValue.lowercased().split(separator: " ")
    shown = words.isEmpty ? all : all.filter { command in
      let text = "\(command.path) \(command.title)".lowercased()
      return words.allSatisfy { text.contains($0) }
    }
    table.reloadData()
    if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
  }

  func controlTextDidChange(_ obj: Notification) { filter() }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.moveDown(_:)): move(1)
    case #selector(NSResponder.moveUp(_:)): move(-1)
    case #selector(NSResponder.insertNewline(_:)): runSelected()
    case #selector(NSResponder.cancelOperation(_:)): orderOut(nil)
    default: return false
    }
    return true
  }

  private func move(_ by: Int) {
    guard !shown.isEmpty else { return }
    let row = min(max(table.selectedRow + by, 0), shown.count - 1)
    table.selectRowIndexes([row], byExtendingSelection: false)
    table.scrollRowToVisible(row)
  }

  @objc private func runSelected() {
    guard shown.indices.contains(table.selectedRow) else { return }
    let item = shown[table.selectedRow].item
    orderOut(nil)
    guard let action = item.action else { return }
    NSApp.sendAction(action, to: item.target, from: item)
  }

  override func resignKey() {
    super.resignKey()
    orderOut(nil)
  }

  func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let command = shown[row]
    let title = textLabel(command.title, size: 13.5, weight: .medium)
    let path = textLabel(command.path, size: 11.5, color: .tertiaryLabelColor)
    let key = textLabel(command.key, size: 12, color: .secondaryLabelColor)
    key.font = monoFont(12)
    path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let row = NSStackView(views: [title, path, NSView(), key])
    row.spacing = 10
    row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 10)
    return row
  }
}

extension AppDelegate {
  @objc func showPalette() {
    let panel = palette ?? CommandPalette()
    palette = panel
    panel.open(over: window)
  }
}
