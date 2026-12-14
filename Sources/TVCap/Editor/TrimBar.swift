import AppKit

final class TrimBar: NSView {
  var duration: Double = 1
  var start: Double = 0 { didSet { needsDisplay = true } }
  var end: Double = 1 { didSet { needsDisplay = true } }
  var playhead: Double = 0 { didSet { if abs(oldValue - playhead) > 0.001 { needsDisplay = true } } }
  var thumbnails: [CGImage] = [] { didSet { needsDisplay = true } }
  var onTrim: ((Double, Double) -> Void)?
  var onWillTrim: (() -> Void)?
  var onScrub: ((Double) -> Void)?
  private enum Drag { case start, end, playhead }
  private var drag: Drag?
  private let handle: CGFloat = 12
  private let shortest = 0.3

  override var isFlipped: Bool { true }

  init() {
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityRole(.slider)
    setAccessibilityLabel("Trim")
  }

  required init?(coder: NSCoder) { fatalError() }

  private var track: CGRect { bounds.insetBy(dx: handle, dy: 2) }

  private func x(_ seconds: Double) -> CGFloat { track.minX + track.width * CGFloat(seconds / max(duration, 0.001)) }

  private func seconds(_ x: CGFloat) -> Double { min(max(Double((x - track.minX) / track.width) * duration, 0), duration) }

  override func draw(_ dirtyRect: NSRect) {
    let strip = track
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: strip, xRadius: 6, yRadius: 6).addClip()
    NSColor(white: 0.16, alpha: 1).setFill()
    strip.fill()
    if let first = thumbnails.first {
      let width = strip.height * CGFloat(first.width) / CGFloat(max(first.height, 1))
      var left = strip.minX
      while left < strip.maxX {
        let pick = thumbnails[min(Int((left - strip.minX + width / 2) / strip.width * CGFloat(thumbnails.count)), thumbnails.count - 1)]
        NSImage(cgImage: pick, size: .zero).draw(in: CGRect(x: left, y: strip.minY, width: width, height: strip.height), from: .zero,
                                                 operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        left += width
      }
    }
    NSColor.black.withAlphaComponent(0.62).setFill()
    CGRect(x: strip.minX, y: strip.minY, width: x(start) - strip.minX, height: strip.height).fill(using: .sourceOver)
    CGRect(x: x(end), y: strip.minY, width: strip.maxX - x(end), height: strip.height).fill(using: .sourceOver)
    NSGraphicsContext.restoreGraphicsState()

    let kept = CGRect(x: x(start) - handle, y: bounds.minY + 0.5, width: x(end) - x(start) + handle * 2, height: bounds.height - 1)
    let outline = NSBezierPath(roundedRect: kept.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
    outline.lineWidth = 3
    accent.setStroke()
    outline.stroke()
    accent.setFill()
    for left in [kept.minX, kept.maxX - handle] {
      let grip = NSBezierPath(roundedRect: CGRect(x: left, y: kept.minY, width: handle, height: kept.height), xRadius: 6, yRadius: 6)
      grip.fill()
      NSColor.black.withAlphaComponent(0.55).setFill()
      CGRect(x: left + handle / 2 - 1, y: kept.midY - 7, width: 2, height: 14).fill(using: .sourceOver)
      accent.setFill()
    }

    let px = x(playhead)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: CGRect(x: px - 1.5, y: bounds.minY - 1, width: 3, height: bounds.height + 2), xRadius: 1.5, yRadius: 1.5).fill()
  }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if abs(point.x - (x(start) - handle / 2)) < handle { drag = .start }
    else if abs(point.x - (x(end) + handle / 2)) < handle { drag = .end }
    else { drag = .playhead }
    if drag != .playhead { onWillTrim?() }
    mouseDragged(with: event)
  }

  override func mouseDragged(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    switch drag {
    case .start:
      start = min(max(seconds(point.x + handle / 2), 0), end - shortest)
      onTrim?(start, end)
    case .end:
      end = max(min(seconds(point.x - handle / 2), duration), start + shortest)
      onTrim?(start, end)
    case .playhead:
      playhead = min(max(seconds(point.x), start), end)
      onScrub?(playhead)
    case nil: break
    }
  }

  override func mouseUp(with event: NSEvent) { drag = nil }

  override func accessibilityValue() -> Any? { "\(formatTime(start)) to \(formatTime(end))" }
}

func formatTime(_ seconds: Double) -> String {
  let tenths = Int((max(seconds, 0) * 10).rounded())
  return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
}
