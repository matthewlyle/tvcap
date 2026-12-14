import AppKit

let accent = NSColor(srgbRed: 0.965, green: 0.722, blue: 0.11, alpha: 1)

func monoFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }

func textLabel(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
  let field = NSTextField(labelWithString: text)
  field.font = .systemFont(ofSize: size, weight: weight)
  field.textColor = color
  field.lineBreakMode = .byTruncatingTail
  return field
}

func sectionHeading(_ text: String) -> NSTextField {
  textLabel(text.uppercased(), size: 10.5, weight: .semibold, color: .tertiaryLabelColor)
}

class FlippedView: NSView { override var isFlipped: Bool { true } }

func pin(_ view: NSView, in parent: NSView, insets: NSEdgeInsets = NSEdgeInsets(), bottom: Bool = true) {
  view.translatesAutoresizingMaskIntoConstraints = false
  parent.addSubview(view)
  var constraints = [
    view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
    view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
    view.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
  ]
  if bottom { constraints.append(view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom)) }
  NSLayoutConstraint.activate(constraints)
}

func springIn(_ view: NSView, from offset: CGFloat = -10) {
  guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
  view.wantsLayer = true
  let spring = CASpringAnimation(keyPath: "transform.translation.y")
  spring.fromValue = offset
  spring.toValue = 0
  spring.damping = 15
  spring.stiffness = 260
  spring.duration = spring.settlingDuration
  view.layer?.add(spring, forKey: "springIn")
}
