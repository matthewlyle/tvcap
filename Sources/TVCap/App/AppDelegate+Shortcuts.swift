import AppKit

extension AppDelegate {
  func refreshMacrosPanel() {
    if let sidebar, sidebar.tab == .macros { sidebar.macros.rebuild() }
  }

  @objc func openShortcut(_ sender: Any?) {
    let index = (sender as? NSButton)?.tag ?? (sender as? NSMenuItem)?.tag ?? -1
    let shortcuts = loadShortcuts()
    guard shortcuts.indices.contains(index) else { return }
    let shortcut = shortcuts[index]
    remote.send("launch \(shortcut.open)") { [weak self] reply in
      self?.flash(reply.hasPrefix("ok") ? "Opening \(shortcut.name)" : reply)
    }
  }

  @objc func editShortcuts() {
    _ = loadShortcuts()
    NSWorkspace.shared.open(Paths.shortcuts)
  }

  @objc func revealMacro(_ item: NSMenuItem) {
    guard let name = item.representedObject as? String else { return }
    NSWorkspace.shared.activateFileViewerSelecting([Paths.macros.appendingPathComponent("\(name).json")])
  }

  @objc func deleteMacro(_ item: NSMenuItem) {
    guard let name = item.representedObject as? String else { return }
    try? FileManager.default.trashItem(at: Paths.macros.appendingPathComponent("\(name).json"), resultingItemURL: nil)
    refreshMacrosPanel()
  }

  func fillShortcutsMenu(_ menu: NSMenu) {
    menu.removeAllItems()
    for (index, shortcut) in loadShortcuts().enumerated() {
      let item = NSMenuItem(title: shortcut.name, action: #selector(openShortcut(_:)), keyEquivalent: shortcut.key ?? "")
      item.keyEquivalentModifierMask = .control
      item.tag = index
      item.target = self
      menu.addItem(item)
    }
    menu.addItem(.separator())
    let edit = NSMenuItem(title: "Edit Shortcuts…", action: #selector(editShortcuts), keyEquivalent: "")
    edit.target = self
    menu.addItem(edit)
  }
}
