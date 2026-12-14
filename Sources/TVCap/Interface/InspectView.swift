import AppKit

final class InspectView: FlippedView {
  let safeArea = NSSwitch()
  private let source = textLabel("", size: 12, color: Ink.tertiary)
  private let fps = StatTile("Frame rate"), delay = StatTile("Screen delay"), picture = StatTile("Picture")

  init() {
    super.init(frame: .zero)
    safeArea.controlSize = .small
    safeArea.setAccessibilityLabel("Safe area")
    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)
    let overlayRow = cardRow([IconTile("rectangle.dashed", tint: .systemBlue), textLabel("Safe area", size: 13, weight: .medium, color: Ink.primary),
                              spacer, safeArea], spacing: 10, insets: NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10))

    let grid = NSGridView(views: [[fps, delay, picture]])
    grid.columnSpacing = 8
    for column in 0..<3 { grid.column(at: column).width = 82 }
    for tile in [fps, delay, picture] { tile.widthAnchor.constraint(equalToConstant: 82).isActive = true }

    let page = sidebarPage([
      (groupHeader("Overlays"), Card([overlayRow])),
      (groupHeader("Stream", detail: source), grid),
    ])
    pin(page, in: self, bottom: false)
  }

  required init?(coder: NSCoder) { fatalError() }

  func update(safeAreaOn: Bool, source name: String, fps rate: Int, delay ms: Double?, height: Int) {
    let state: NSControl.StateValue = safeAreaOn ? .on : .off
    if safeArea.state != state { safeArea.state = state }
    if source.stringValue != name { source.stringValue = name }
    fps.set("\(rate)", "fps")
    delay.set(ms.map { String(format: "%.0f", $0) } ?? "–", ms == nil ? "" : "ms")
    picture.set(height > 0 ? "\(height)" : "–", height > 0 ? "p" : "")
  }
}
