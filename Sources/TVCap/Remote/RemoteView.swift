import AppKit

final class RemoteView: NSView {
  var onButton: ((Bool, String) -> Void)?
  static let size = NSSize(width: 156, height: 366)

  private let padCenter = NSPoint(x: 78, y: 92)
  private let padRadius: CGFloat = 66
  private let selectRadius: CGFloat = 29
  private let small: CGFloat = 50
  private lazy var buttons: [(key: String, symbol: String, rect: NSRect)] = [
    ("menu", "chevron.left", NSRect(x: 19, y: 182, width: small, height: small)),
    ("home", "tv", NSRect(x: 87, y: 182, width: small, height: small)),
    ("play_pause", "playpause.fill", NSRect(x: 19, y: 246, width: small, height: small)),
  ]
  private let volume = NSRect(x: 87, y: 246, width: 50, height: 104)
  private var pressed: String?
  private var lit: String?
  var onScroll: ((NSEvent) -> Void)?

  func light(_ key: String, _ down: Bool) {
    lit = down ? key : (lit == key ? nil : lit)
    needsDisplay = true
  }

  override func scrollWheel(with event: NSEvent) { onScroll?(event) }

  private lazy var parts: [RemotePart] = {
    let c = padCenter, r = padRadius, s = selectRadius
    let pad: [(String, String, NSRect)] = [
      ("up", "Up", NSRect(x: c.x - s, y: c.y - r, width: s * 2, height: r - s)),
      ("down", "Down", NSRect(x: c.x - s, y: c.y + s, width: s * 2, height: r - s)),
      ("left", "Left", NSRect(x: c.x - r, y: c.y - s, width: r - s, height: s * 2)),
      ("right", "Right", NSRect(x: c.x + s, y: c.y - s, width: r - s, height: s * 2)),
      ("select", "Select", NSRect(x: c.x - s, y: c.y - s, width: s * 2, height: s * 2)),
    ]
    let labels = ["menu": "Back", "home": "TV", "play_pause": "Play or pause"]
    let others = buttons.map { ($0.key, labels[$0.key] ?? $0.key, $0.rect) } + [
      ("volume_up", "Volume up", NSRect(x: volume.minX, y: volume.minY, width: volume.width, height: volume.height / 2)),
      ("volume_down", "Volume down", NSRect(x: volume.minX, y: volume.midY, width: volume.width, height: volume.height / 2)),
    ]
    return (pad + others).map { RemotePart(remote: self, key: $0.0, label: $0.1, rect: $0.2) }
  }()

  override func accessibilityChildren() -> [Any]? { parts }

  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { Self.size }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  private func key(at point: NSPoint) -> String? {
    let dx = point.x - padCenter.x, dy = point.y - padCenter.y
    let distance = hypot(dx, dy)
    if distance <= selectRadius { return "select" }
    if distance <= padRadius {
      if abs(dx) > abs(dy) { return dx > 0 ? "right" : "left" }
      return dy > 0 ? "down" : "up"
    }
    if let button = buttons.first(where: { NSBezierPath(ovalIn: $0.rect).contains(point) }) { return button.key }
    if NSBezierPath(roundedRect: volume, xRadius: 25, yRadius: 25).contains(point) {
      return point.y < volume.midY ? "volume_up" : "volume_down"
    }
    return nil
  }

  override func mouseDown(with event: NSEvent) {
    guard let key = key(at: convert(event.locationInWindow, from: nil)) else { return }
    pressed = key
    needsDisplay = true
    onButton?(true, key)
  }

  override func mouseUp(with event: NSEvent) {
    guard let key = pressed else { return }
    pressed = nil
    needsDisplay = true
    onButton?(false, key)
  }

  func release() {
    if pressed != nil { mouseUp(with: NSEvent()) }
  }

  override func draw(_ dirtyRect: NSRect) {
    let pressed = self.pressed ?? lit
    let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 34, yRadius: 34)
    NSGradient(colors: [NSColor(white: 0.86, alpha: 1), NSColor(white: 0.74, alpha: 1), NSColor(white: 0.80, alpha: 1)],
               atLocations: [0, 0.55, 1], colorSpace: .sRGB)?.draw(in: body, angle: 0)
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    for x in stride(from: CGFloat(3), to: bounds.width, by: 3) {
      NSColor.white.withAlphaComponent(x.truncatingRemainder(dividingBy: 9) == 0 ? 0.06 : 0.025).setFill()
      NSRect(x: x, y: 0, width: 1, height: bounds.height).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.7).setStroke()
    body.lineWidth = 1.5
    body.stroke()
    NSColor.black.withAlphaComponent(0.25).setStroke()
    let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 35, yRadius: 35)
    outer.lineWidth = 1
    outer.stroke()

    let black = NSColor(white: 0.07, alpha: 1)
    let blackPressed = NSColor(white: 0.18, alpha: 1)
    let pad = NSRect(x: padCenter.x - padRadius, y: padCenter.y - padRadius, width: padRadius * 2, height: padRadius * 2)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = 2
    shadow.shadowOffset = NSSize(width: 0, height: -1)
    shadow.set()
    black.setFill()
    NSBezierPath(ovalIn: pad).fill()
    NSGraphicsContext.restoreGraphicsState()

    let angles: [String: CGFloat] = ["right": 0, "down": 90, "left": 180, "up": 270]
    if let pressed, let angle = angles[pressed] {
      let arc = NSBezierPath()
      arc.appendArc(withCenter: padCenter, radius: padRadius - 7, startAngle: angle - 32, endAngle: angle + 32)
      arc.lineWidth = 6
      arc.lineCapStyle = .round
      NSGraphicsContext.saveGraphicsState()
      let glow = NSShadow()
      glow.shadowColor = NSColor.white.withAlphaComponent(0.9)
      glow.shadowBlurRadius = 8
      glow.set()
      NSColor.white.withAlphaComponent(0.85).setStroke()
      arc.stroke()
      NSGraphicsContext.restoreGraphicsState()
    }
    NSColor.white.withAlphaComponent(0.55).setFill()
    for angle in angles.values {
      let r = padRadius - 13
      let x = padCenter.x + r * cos(angle * .pi / 180), y = padCenter.y + r * sin(angle * .pi / 180)
      NSBezierPath(ovalIn: NSRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)).fill()
    }
    let center = NSRect(x: padCenter.x - selectRadius, y: padCenter.y - selectRadius, width: selectRadius * 2, height: selectRadius * 2)
    (pressed == "select" ? blackPressed : NSColor(white: 0.1, alpha: 1)).setFill()
    NSBezierPath(ovalIn: center).fill()
    NSColor.white.withAlphaComponent(pressed == "select" ? 0.35 : 0.1).setStroke()
    NSBezierPath(ovalIn: center.insetBy(dx: 0.5, dy: 0.5)).stroke()

    for button in buttons {
      (pressed == button.key ? blackPressed : black).setFill()
      NSBezierPath(ovalIn: button.rect).fill()
      symbol(button.symbol, in: button.rect)
    }

    let pill = NSBezierPath(roundedRect: volume, xRadius: 25, yRadius: 25)
    black.setFill()
    pill.fill()
    if let pressed, pressed.hasPrefix("volume") {
      let half = pressed == "volume_up"
        ? NSRect(x: volume.minX, y: volume.minY, width: volume.width, height: volume.height / 2)
        : NSRect(x: volume.minX, y: volume.midY, width: volume.width, height: volume.height / 2)
      NSGraphicsContext.saveGraphicsState()
      pill.addClip()
      blackPressed.setFill()
      half.fill()
      NSGraphicsContext.restoreGraphicsState()
    }
    symbol("plus", in: NSRect(x: volume.minX, y: volume.minY, width: volume.width, height: volume.height / 2))
    symbol("minus", in: NSRect(x: volume.minX, y: volume.midY, width: volume.width, height: volume.height / 2))
  }

  private func symbol(_ name: String, in rect: NSRect) {
    let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
      .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.9)]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
    let size = image.size
    image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
  }
}


// MARK: - Accessibility

final class RemotePart: NSAccessibilityElement {
  weak var remote: RemoteView?
  let key: String
  let rect: NSRect

  init(remote: RemoteView, key: String, label: String, rect: NSRect) {
    self.remote = remote
    self.key = key
    self.rect = rect
    super.init()
    setAccessibilityRole(.button)
    setAccessibilityLabel(label)
    setAccessibilityParent(remote)
  }

  override func accessibilityFrame() -> NSRect {
    guard let remote else { return .zero }
    return NSAccessibility.screenRect(fromView: remote, rect: rect)
  }

  override func accessibilityPerformPress() -> Bool {
    guard let remote else { return false }
    remote.onButton?(true, key)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak remote, key] in remote?.onButton?(false, key) }
    return true
  }
}

extension RemoteView {
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Siri Remote" }
}
