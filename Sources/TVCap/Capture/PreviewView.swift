import AppKit

let buttonKeys: [UInt16: String] = [123: "left", 124: "right", 125: "down", 126: "up", 36: "select", 76: "select", 53: "menu", 51: "menu", 49: "play_pause"]

let keyLabels: [String: String] = [
  "left": "←", "right": "→", "up": "↑", "down": "↓", "select": "Select", "menu": "Back",
  "play_pause": "Play/Pause", "home": "Home", "skip_backward": "Skip back", "skip_forward": "Skip ahead",
]

final class PreviewView: NSView {
  var onButton: ((Bool, String) -> Void)?
  var onTap: ((String) -> Void)?
  var onHelp: (() -> Void)?
  var onMouseMoved: (() -> Void)?
  var onSwipe: ((CGFloat, CGFloat, Double) -> Void)?
  var onDoubleClick: (() -> Void)?
  let video = MetalPreviewView(frame: .zero)
  let overlay = OverlayView()
  private var swipe = (dx: CGFloat(0), dy: CGFloat(0), started: Date())
  private var held: [UInt16: String] = [:]

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    video.translatesAutoresizingMaskIntoConstraints = false
    overlay.translatesAutoresizingMaskIntoConstraints = false
    for view in [video, overlay] as [NSView] {
      addSubview(view)
      NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(equalTo: trailingAnchor),
        view.topAnchor.constraint(equalTo: topAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor),
      ])
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  override var acceptsFirstResponder: Bool { true }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { return onDoubleClick?() ?? () }
    super.mouseDown(with: event)
  }

  override func scrollWheel(with event: NSEvent) {
    guard event.momentumPhase.isEmpty else { return }
    if event.phase.contains(.began) { swipe = (0, 0, Date()) }
    // Deltas follow the finger only with natural scrolling on.
    let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
    swipe.dx += event.scrollingDeltaX * sign
    swipe.dy += event.scrollingDeltaY * sign
    if event.phase.contains(.ended) {
      let travel = { (v: CGFloat) in min(max(v * 2.5, -450), 450) }
      if hypot(swipe.dx, swipe.dy) > 6 {
        onSwipe?(travel(swipe.dx), travel(swipe.dy), min(max(Date().timeIntervalSince(swipe.started), 0.05), 0.5))
      }
    }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  override func mouseMoved(with event: NSEvent) {
    onMouseMoved?()
  }
  override func mouseEntered(with event: NSEvent) { onMouseMoved?() }

  override func keyDown(with event: NSEvent) {
    if event.isARepeat { return }
    if let button = buttonKeys[event.keyCode] {
      held[event.keyCode] = button
      return onButton?(true, button) ?? ()
    }
    switch event.charactersIgnoringModifiers {
    case "h": onTap?("home")
    case "[": onTap?("skip_backward")
    case "]": onTap?("skip_forward")
    case "?", "/": onHelp?()
    default: super.keyDown(with: event)
    }
  }

  override func keyUp(with event: NSEvent) {
    guard let button = held.removeValue(forKey: event.keyCode) else { return super.keyUp(with: event) }
    onButton?(false, button)
  }

  /// `keyUp` doesn't arrive after the window loses focus.
  func releaseAll() {
    for button in held.values { onButton?(false, button) }
    held.removeAll()
  }
}
