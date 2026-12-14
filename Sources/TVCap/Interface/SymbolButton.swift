import AppKit

final class SymbolButton: NSButton {
  let symbol = NSImageView()
  let caption = NSTextField(labelWithString: "")

  init(_ name: String, tip: String, target: AnyObject, action: Selector) {
    super.init(frame: .zero)
    title = ""
    isBordered = false
    imagePosition = .noImage
    self.target = target
    self.action = action
    toolTip = tip
    setAccessibilityLabel(tip)
    symbol.image = NSImage(systemSymbolName: name, accessibilityDescription: tip)
    symbol.symbolConfiguration = .init(pointSize: 15, weight: .regular)
    symbol.contentTintColor = .labelColor
    caption.font = monoFont(12, .semibold)
    caption.textColor = .labelColor
    caption.isHidden = true
    let row = NSStackView(views: [symbol, caption])
    row.spacing = 5
    row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
    pin(row, in: self)
    heightAnchor.constraint(equalToConstant: 28).isActive = true
    widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
  }

  required init?(coder: NSCoder) { fatalError() }

  func set(symbol name: String, tint: NSColor = .labelColor) {
    symbol.setSymbolImage(NSImage(systemSymbolName: name, accessibilityDescription: toolTip)!, contentTransition: .replace)
    symbol.contentTintColor = tint
  }

  func bounce() {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    symbol.addSymbolEffect(.bounce)
  }

  func pulse(_ on: Bool) {
    if on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { symbol.addSymbolEffect(.pulse, options: .repeating) }
    else { symbol.removeAllSymbolEffects() }
  }
}
