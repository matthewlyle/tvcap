import AppKit

let tvSize = CGSize(width: 1920, height: 1080)

final class OverlayView: NSView {
  var showsSafeArea = UserDefaults.standard.bool(forKey: "showsSafeArea") {
    didSet { UserDefaults.standard.set(showsSafeArea, forKey: "showsSafeArea"); needsDisplay = true; onChange?() }
  }
  var onChange: (() -> Void)?

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  var videoRect: NSRect {
    let fitX = bounds.width / tvSize.width, fitY = bounds.height / tvSize.height
    let scale = abs(fitX / fitY - 1) < 0.02 ? max(fitX, fitY) : min(fitX, fitY)
    let size = CGSize(width: tvSize.width * scale, height: tvSize.height * scale)
    return NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
  }

  override func draw(_ dirtyRect: NSRect) {
    let rect = videoRect
    let scale = rect.width / tvSize.width
    if showsSafeArea { drawSafeArea(rect, scale) }
  }

  private func drawSafeArea(_ rect: NSRect, _ scale: CGFloat) {
    let safe = NSRect(x: rect.minX + 80 * scale, y: rect.minY + 60 * scale,
                      width: rect.width - 160 * scale, height: rect.height - 120 * scale)
    NSColor.black.withAlphaComponent(0.25).setFill()
    let outside = NSBezierPath(rect: rect)
    outside.append(NSBezierPath(rect: safe).reversed)
    outside.fill()
    let line = NSBezierPath(rect: safe.insetBy(dx: 0.5, dy: 0.5))
    line.setLineDash([6, 4], count: 2, phase: 0)
    NSColor.systemYellow.withAlphaComponent(0.9).setStroke()
    line.stroke()
    tag("Safe area", at: NSPoint(x: safe.minX + 6, y: safe.maxY - 22))
  }

  private func tag(_ text: String, at point: NSPoint) {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white,
    ]
    let string = NSAttributedString(string: text, attributes: attributes)
    let size = string.size()
    let pill = NSRect(x: point.x, y: point.y, width: size.width + 12, height: size.height + 6)
    NSColor.black.withAlphaComponent(0.7).setFill()
    NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
    string.draw(at: NSPoint(x: pill.minX + 6, y: pill.minY + 3))
  }
}
