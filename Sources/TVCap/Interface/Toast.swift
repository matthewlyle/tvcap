import AppKit

final class Toast: NSView {
  typealias Action = (title: String, run: () -> Void)

  private let label = textLabel("", size: 13, weight: .medium)
  private let buttons = NSStackView()
  private var actions: [Action] = []
  private var hideWork: DispatchWorkItem?
  private var hovering = false
  private var lingers = false

  init() {
    super.init(frame: .zero)
    buttons.spacing = 6
    let row = NSStackView(views: [label, buttons])
    row.spacing = 12
    let capsule = glass(row, radius: 18, padding: NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 10))
    pin(capsule, in: self)
    alphaValue = 0
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(_ text: String, action: String? = nil, _ handler: (() -> Void)? = nil) {
    show(text, actions: action.map { title in [(title, { handler?() })] } ?? [])
  }

  func show(_ text: String, actions: [Action]) {
    label.stringValue = text
    self.actions = actions
    buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (index, action) in actions.enumerated() {
      let button = NSButton(title: action.title, target: self, action: #selector(run(_:)))
      button.bezelStyle = .push
      button.controlSize = .small
      button.tag = index
      buttons.addArrangedSubview(button)
    }
    buttons.isHidden = actions.isEmpty
    lingers = !actions.isEmpty
    if alphaValue < 0.5 { springIn(self) }
    animator().alphaValue = 1
    scheduleHide()
  }

  private func scheduleHide() {
    hideWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.hovering else { return }
      NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self.animator().alphaValue = 0 }
    }
    hideWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (lingers ? 6 : 2.5), execute: work)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
  }

  override func mouseEntered(with event: NSEvent) { hovering = true }

  override func mouseExited(with event: NSEvent) {
    hovering = false
    if alphaValue > 0.5 { scheduleHide() }
  }

  @objc private func run(_ sender: NSButton) {
    guard actions.indices.contains(sender.tag) else { return }
    actions[sender.tag].run()
    hovering = false
    hideWork?.cancel()
    NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self.animator().alphaValue = 0 }
  }

  // A view at zero alpha still takes clicks.
  override func hitTest(_ point: NSPoint) -> NSView? { alphaValue < 0.1 ? nil : super.hitTest(point) }
}
