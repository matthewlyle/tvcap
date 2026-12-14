import AppKit

extension NSToolbarItem.Identifier {
  static let shot = Self("shot"), record = Self("record")
  static let pill = Self("pill"), palette = Self("palette"), sidebar = Self("sidebarToggle")
}

extension AppDelegate: NSToolbarDelegate {
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.shot, .record, .flexibleSpace, .pill, .flexibleSpace, .palette, .sidebar]
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    func button(_ symbol: String, _ label: String, _ tip: String, _ action: Selector) -> NSToolbarItem {
      let item = NSToolbarItem(itemIdentifier: id)
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      item.label = label
      item.toolTip = tip
      item.target = self
      item.action = action
      item.isBordered = true
      return item
    }
    switch id {
    case .shot:
      let control = SymbolButton("camera", tip: "Screenshot, also copied (⌘S)", target: self, action: #selector(takeScreenshot))
      shotControl = control
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = control
      item.isBordered = true
      item.label = "Screenshot"
      return item
    case .palette: return button("command", "Commands", "All commands (⇧⌘P)", #selector(showPalette))
    case .sidebar: return button("sidebar.right", "Sidebar", "Show or hide the sidebar (⌃⌘S)", #selector(toggleSidebar))
    case .record:
      let control = SymbolButton("record.circle", tip: "Record (⌘R)", target: self, action: #selector(toggleRecording))
      control.symbol.contentTintColor = .systemRed
      recordControl = control
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = control
      item.isBordered = true
      item.label = "Record"
      return item
    case .pill:
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = pill
      item.label = "Connection"
      // Unbordered items get no glass.
      item.isBordered = false
      return item
    default: return nil
    }
  }
}
