import AppKit

final class ConnectingView: NSView {
  let title = textLabel("", size: 15, weight: .semibold)
  let wake = NSButton(title: "Wake TV", target: nil, action: nil)
  private let spinner = NSProgressIndicator()
  private let icon = NSImageView()
  private let detail = textLabel("Waiting for the first picture over AirPlay", size: 12, color: .secondaryLabelColor)
  private(set) var isWaiting = false
  private var wakeCapsule = NSView()

  init() {
    super.init(frame: .zero)
    spinner.style = .spinning
    spinner.controlSize = .regular
    spinner.startAnimation(nil)
    icon.image = NSImage(systemSymbolName: "moon.zzz.fill", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 34, weight: .regular))
    icon.contentTintColor = .secondaryLabelColor
    icon.isHidden = true
    detail.alignment = .center
    wake.isBordered = false
    wake.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
    wake.imagePosition = .imageLeading
    wake.imageHugsTitle = true
    wake.contentTintColor = .white
    wake.attributedTitle = NSAttributedString(string: " Wake TV", attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .medium)])
    wakeCapsule = glass(wake, radius: 17, padding: NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 18))
    wakeCapsule.isHidden = true
    let stack = NSStackView(views: [spinner, icon, title, detail, wakeCapsule])
    stack.orientation = .vertical
    stack.spacing = 10
    stack.setCustomSpacing(16, after: spinner)
    stack.setCustomSpacing(16, after: icon)
    stack.setCustomSpacing(20, after: detail)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor)])
  }

  required init?(coder: NSCoder) { fatalError() }

  func showWaiting(for name: String, overPicture: Bool = false) {
    guard !isWaiting else { return }
    isWaiting = true
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    wake.isEnabled = true
    spinner.isHidden = true
    icon.isHidden = false
    title.stringValue = overPicture ? "\(name) fell asleep" : "\(name) seems to be asleep"
    detail.stringValue = "The picture appears here as soon as the TV wakes up."
    wakeCapsule.isHidden = false
    wakeCapsule.alphaValue = 1
    springIn(self, from: 6)
  }

  func reset() {
    isWaiting = false
    layer?.backgroundColor = nil
    spinner.isHidden = false
    icon.isHidden = true
    wakeCapsule.isHidden = true
    wake.isEnabled = true
  }

  func showWaking() {
    wake.isEnabled = false
    wakeCapsule.alphaValue = 0.5
    detail.stringValue = "Waking the TV…"
  }

  func wakeFailed(_ reason: String) {
    wake.isEnabled = true
    wakeCapsule.alphaValue = 1
    detail.stringValue = "Couldn’t wake it: \(reason)"
  }
}
