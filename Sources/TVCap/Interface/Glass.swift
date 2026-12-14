import AppKit

final class GlassContent: NSView {
  weak var button: NSButton?
  override var mouseDownCanMoveWindow: Bool { button == nil }
  override func mouseDown(with event: NSEvent) {
    guard let button, button.isEnabled, !button.isHidden else { return super.mouseDown(with: event) }
    button.performClick(nil)
  }
}

func glass(_ content: NSView, radius: CGFloat, padding: NSEdgeInsets) -> NSGlassEffectView {
  let inner = GlassContent()
  inner.button = content as? NSButton
  content.translatesAutoresizingMaskIntoConstraints = false
  inner.addSubview(content)
  NSLayoutConstraint.activate([
    content.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: padding.left),
    content.trailingAnchor.constraint(equalTo: inner.trailingAnchor, constant: -padding.right),
    content.topAnchor.constraint(equalTo: inner.topAnchor, constant: padding.top),
    content.bottomAnchor.constraint(equalTo: inner.bottomAnchor, constant: -padding.bottom),
  ])
  let view = NSGlassEffectView()
  view.cornerRadius = radius
  view.tintColor = NSColor.black.withAlphaComponent(0.45)
  view.contentView = inner
  view.translatesAutoresizingMaskIntoConstraints = false
  return view
}

func iconButton(_ symbol: String, _ tip: String, _ target: AnyObject, _ action: Selector, size: CGFloat = 17) -> NSButton {
  let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: target, action: action)
  button.isBordered = false
  button.toolTip = tip
  button.refusesFirstResponder = true
  button.imageScaling = .scaleNone
  button.symbolConfiguration = .init(pointSize: size, weight: .medium)
  button.contentTintColor = .labelColor
  button.translatesAutoresizingMaskIntoConstraints = false
  NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 32), button.heightAnchor.constraint(equalToConstant: 32)])
  return button
}
