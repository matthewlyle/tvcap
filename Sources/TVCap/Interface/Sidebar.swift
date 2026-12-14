import AppKit

final class Sidebar: NSView {
  enum Tab: Int { case remote, macros, inspect }

  let remote = RemoteView()
  let macros: MacrosPanel
  let inspect = InspectView()
  private let tabs = NSSegmentedControl(labels: ["Remote", "Macros", "Inspect"], trackingMode: .selectOne, target: nil, action: nil)
  private var pages: [NSView] = []
  static let width: CGFloat = 296

  init(app: AppDelegate) {
    macros = MacrosPanel(app: app)
    super.init(frame: .zero)
    tabs.segmentStyle = .automatic
    tabs.target = self
    tabs.action = #selector(tabChanged)
    for i in 0..<3 { tabs.setWidth(84, forSegment: i) }

    let remotePage = FlippedView()
    func keys(_ caps: [String], _ does: String) -> NSView {
      let row = NSStackView(views: caps.map { Keycap($0) } + [textLabel(does, size: 11, color: Ink.secondary)])
      row.spacing = 3
      row.setCustomSpacing(6, after: row.views[caps.count - 1])
      return row
    }
    let hint = NSGridView(views: [
      [keys(["←", "↑", "↓", "→"], "Move"), keys(["⏎"], "Select")],
      [keys(["esc"], "Back"), keys(["⌥⏎"], "Long press")],
      [keys(["space"], "Play or pause"), keys(["H"], "Home")],
    ])
    hint.rowSpacing = 7
    hint.columnSpacing = 18
    hint.setAccessibilityLabel("Arrow keys move, Return selects, Escape goes back, Option-Return is a long press, Space plays or pauses, H goes home")
    remote.translatesAutoresizingMaskIntoConstraints = false
    hint.translatesAutoresizingMaskIntoConstraints = false
    remotePage.addSubview(remote)
    remotePage.addSubview(hint)
    NSLayoutConstraint.activate([
      remote.centerXAnchor.constraint(equalTo: remotePage.centerXAnchor),
      remote.topAnchor.constraint(equalTo: remotePage.topAnchor, constant: 12),
      remote.widthAnchor.constraint(equalToConstant: RemoteView.size.width),
      remote.heightAnchor.constraint(equalToConstant: RemoteView.size.height),
      hint.centerXAnchor.constraint(equalTo: remotePage.centerXAnchor),
      hint.topAnchor.constraint(equalTo: remote.bottomAnchor, constant: 16),
    ])

    let macrosPage = NSScrollView()
    macrosPage.drawsBackground = false
    macrosPage.hasVerticalScroller = true
    macrosPage.autohidesScrollers = true
    macrosPage.scrollerStyle = .overlay
    macrosPage.automaticallyAdjustsContentInsets = false
    let macrosContent = FlippedView()
    pin(macros.view, in: macrosContent, insets: NSEdgeInsets(top: 0, left: 0, bottom: 14, right: 0))
    macrosContent.translatesAutoresizingMaskIntoConstraints = false
    macrosPage.documentView = macrosContent
    NSLayoutConstraint.activate([
      macrosContent.leadingAnchor.constraint(equalTo: macrosPage.contentView.leadingAnchor),
      macrosContent.trailingAnchor.constraint(equalTo: macrosPage.contentView.trailingAnchor),
      macrosContent.topAnchor.constraint(equalTo: macrosPage.contentView.topAnchor),
    ])

    pages = [remotePage, macrosPage, inspect]
    let header = NSView()
    tabs.translatesAutoresizingMaskIntoConstraints = false
    header.addSubview(tabs)
    NSLayoutConstraint.activate([
      tabs.centerXAnchor.constraint(equalTo: header.centerXAnchor),
      tabs.topAnchor.constraint(equalTo: header.topAnchor, constant: 14),
      tabs.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -10),
    ])
    header.translatesAutoresizingMaskIntoConstraints = false
    addSubview(header)
    NSLayoutConstraint.activate([
      header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
      header.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
    ])
    let body = NSView()
    body.translatesAutoresizingMaskIntoConstraints = false
    addSubview(body)
    NSLayoutConstraint.activate([
      body.leadingAnchor.constraint(equalTo: leadingAnchor), body.trailingAnchor.constraint(equalTo: trailingAnchor),
      body.topAnchor.constraint(equalTo: header.bottomAnchor), body.bottomAnchor.constraint(equalTo: bottomAnchor),
      widthAnchor.constraint(equalToConstant: Self.width),
    ])
    for page in pages { pin(page, in: body) }
    select(Tab(rawValue: Prefs.sidebarTab) ?? .remote)
  }

  required init?(coder: NSCoder) { fatalError() }

  var tab: Tab { Tab(rawValue: tabs.selectedSegment) ?? .remote }

  func select(_ tab: Tab) {
    tabs.selectedSegment = tab.rawValue
    for (i, page) in pages.enumerated() { page.isHidden = i != tab.rawValue }
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window != nil {
      let page = pages[tab.rawValue]
      page.alphaValue = 0
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.18
        page.animator().alphaValue = 1
      }
      springIn(page, from: 6)
    }
    Prefs.sidebarTab = tab.rawValue
    if tab == .macros { macros.rebuild() }
  }

  @objc private func tabChanged() { select(Tab(rawValue: tabs.selectedSegment) ?? .remote) }
}
