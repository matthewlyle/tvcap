import AppKit

final class SettingsWindow: NSWindowController {
  private weak var app: AppDelegate?
  private let device = NSPopUpButton()
  private let folder = NSPathControl()
  private let smooth = NSButton(checkboxWithTitle: "Smooth motion", target: nil, action: nil)
  private let note = textLabel("", size: 11, color: .secondaryLabelColor)

  init(app: AppDelegate) {
    self.app = app
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "TVCap Settings"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    super.init(window: window)

    device.target = self
    device.action = #selector(deviceChanged)
    folder.url = Prefs.capturesDir
    folder.pathStyle = .popUp
    folder.target = self
    folder.action = #selector(folderChanged)
    folder.allowedTypes = ["public.folder"]
    (folder.cell as? NSPathCell)?.allowedTypes = ["public.folder"]
    folder.delegate = nil
    smooth.state = Prefs.smoothsMotion ? .on : .off
    smooth.target = self
    smooth.action = #selector(smoothChanged)
    let smoothHint = textLabel("Plays frames evenly at the TV's rhythm, about 0.1 s behind it.\nTurn off for the lowest delay while pressing buttons.", size: 11, color: .secondaryLabelColor)
    note.maximumNumberOfLines = 2
    note.preferredMaxLayoutWidth = 300

    func page(_ rows: [[NSView]], label: String, symbol: String) -> NSTabViewItem {
      let grid = NSGridView(views: rows)
      grid.column(at: 0).xPlacement = .trailing
      grid.rowAlignment = .firstBaseline
      grid.rowSpacing = 12
      grid.columnSpacing = 10
      let controller = NSViewController()
      controller.view = NSView()
      pin(grid, in: controller.view, insets: NSEdgeInsets(top: 24, left: 30, bottom: 24, right: 30))
      controller.title = label
      let item = NSTabViewItem(viewController: controller)
      item.label = label
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      return item
    }
    let general = page([
      [textLabel("Apple TV:"), device],
      [textLabel("Save captures to:"), folder],
      [NSGridCell.emptyContentView, note],
    ], label: "General", symbol: "gearshape")
    let capturePage = page([
      [textLabel("Motion:"), smooth],
      [NSGridCell.emptyContentView, smoothHint],
    ], label: "Capture", symbol: "record.circle")
    if let grid = capturePage.viewController?.view.subviews.first as? NSGridView { grid.row(at: 1).topPadding = -8 }
    folder.widthAnchor.constraint(equalToConstant: 280).isActive = true
    let tabs = NSTabViewController()
    tabs.tabStyle = .toolbar
    tabs.addTabViewItem(general)
    tabs.addTabViewItem(capturePage)
    window.contentViewController = tabs
    window.toolbarStyle = .preference
  }

  required init?(coder: NSCoder) { fatalError() }

  func open() {
    device.removeAllItems()
    var names = AppleTV.devices().map(\.localizedName)
    if Prefs.hasDeviceName, !names.contains(Prefs.deviceName) { names.insert(Prefs.deviceName, at: 0) }
    device.addItems(withTitles: names)
    device.selectItem(withTitle: Prefs.deviceName)
    folder.url = Prefs.capturesDir
    window?.center()
    showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func needsReopen() { note.stringValue = "Takes effect when TVCap next opens." }

  @objc private func deviceChanged() {
    guard let name = device.titleOfSelectedItem, name != Prefs.deviceName else { return }
    Prefs.deviceName = name
    needsReopen()
  }

  @objc private func folderChanged() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = Prefs.capturesDir
    guard panel.runModal() == .OK, let url = panel.url else { folder.url = Prefs.capturesDir; return }
    Prefs.capturesDir = url
    folder.url = url
  }

  @objc private func smoothChanged() { app?.setSmoothMotion(smooth.state == .on) }
}

extension AppDelegate {
  @objc func showSettings() {
    let controller = settingsWindow ?? SettingsWindow(app: self)
    settingsWindow = controller
    NSApp.setActivationPolicy(.regular)
    controller.open()
  }
}
