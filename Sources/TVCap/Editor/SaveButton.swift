import AppKit

final class SaveButton: NSButton {
  var label = "Save" { didSet { needsDisplay = true; setAccessibilityLabel(label) } }
  var progress: CGFloat? { didSet { needsDisplay = true } }
  private var pressed = false { didSet { needsDisplay = true } }

  init() {
    super.init(frame: .zero)
    title = ""
    isBordered = false
    setAccessibilityLabel(label)
    toolTip = "Save beside the original (⌘S)"
    heightAnchor.constraint(equalToConstant: 34).isActive = true
  }

  required init?(coder: NSCoder) { fatalError() }

  override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 34) }

  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    pressed = true
    defer { pressed = false }
    while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let inside = bounds.contains(convert(next.locationInWindow, from: nil))
      if next.type == .leftMouseUp {
        if inside { sendAction(action, to: target) }
        return
      }
      pressed = inside
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    let shape = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
    let busy = progress != nil
    if pressed {
      NSColor.white.withAlphaComponent(0.12).setFill()
      shape.fill()
    }
    if let progress {
      NSGraphicsContext.saveGraphicsState()
      shape.addClip()
      NSColor.white.withAlphaComponent(0.28).setFill()
      NSRect(x: 0, y: 0, width: bounds.width * max(0, min(1, progress)), height: bounds.height).fill()
      NSGraphicsContext.restoreGraphicsState()
    }
    let alpha: CGFloat = isEnabled || busy ? 1 : 0.45
    let text = NSAttributedString(string: label, attributes: [
      .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
      .foregroundColor: NSColor.white.withAlphaComponent(0.96 * alpha),
    ])
    let size = text.size()
    text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    if !busy {
      let key = NSAttributedString(string: "⌘S", attributes: [
        .font: NSFont.systemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.45 * alpha),
      ])
      let keySize = key.size()
      key.draw(at: NSPoint(x: bounds.width - keySize.width - 14, y: (bounds.height - keySize.height) / 2))
    }
  }
}
