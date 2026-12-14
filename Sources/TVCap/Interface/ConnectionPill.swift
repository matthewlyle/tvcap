import AppKit

final class ConnectionPill: NSView {
  private let dot = NSView()
  private let label = NSTextField(labelWithString: "")

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 13
    layer?.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor
    dot.wantsLayer = true
    dot.layer?.cornerRadius = 4
    label.font = monoFont(12, .medium)
    label.textColor = .labelColor
    let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)!)
    chevron.symbolConfiguration = .init(pointSize: 8, weight: .bold)
    chevron.contentTintColor = .tertiaryLabelColor
    let row = NSStackView(views: [dot, label, chevron])
    row.spacing = 7
    row.edgeInsets = NSEdgeInsets(top: 0, left: 11, bottom: 0, right: 11)
    pin(row, in: self)
    setAccessibilityRole(.popUpButton)
    setAccessibilityLabel("Source")
    NSLayoutConstraint.activate([
      dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8),
      heightAnchor.constraint(equalToConstant: 26),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func set(_ text: String, color: NSColor, tip: String) {
    if label.stringValue != text { label.stringValue = text }
    dot.layer?.backgroundColor = color.cgColor
    toolTip = tip + " Click to change the source."
  }

  var fillMenu: ((NSMenu) -> Void)?

  // In the title bar a click would otherwise drag the window.
  override var mouseDownCanMoveWindow: Bool { false }

  override func mouseDown(with event: NSEvent) {
    guard let fillMenu else { return }
    let menu = NSMenu(title: "Source")
    fillMenu(menu)
    layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: self)
    layer?.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor
  }
}
