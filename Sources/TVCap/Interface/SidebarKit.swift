import AppKit

// MARK: - Sidebar building blocks

enum Ink {
  static let primary = NSColor(white: 1, alpha: 0.94)
  static let secondary = NSColor(white: 1, alpha: 0.6)
  static let tertiary = NSColor(white: 1, alpha: 0.4)
  static let fill = NSColor(white: 1, alpha: 0.07)
}

func sidebarPage(_ sections: [(header: NSView, body: NSView)]) -> NSStackView {
  let stack = NSStackView()
  stack.orientation = .vertical
  stack.alignment = .leading
  stack.spacing = 0
  stack.edgeInsets = NSEdgeInsets(top: 6, left: 16, bottom: 16, right: 16)
  for (header, body) in sections {
    for view in [header, body] {
      stack.addArrangedSubview(view)
      view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
    }
    stack.setCustomSpacing(7, after: header)
    stack.setCustomSpacing(20, after: body)
  }
  return stack
}

func groupHeader(_ title: String, detail: NSTextField? = nil, accessories: [NSView] = []) -> NSStackView {
  let label = textLabel(title, size: 12, weight: .semibold, color: Ink.secondary)
  var views: [NSView] = [label]
  if let detail { views.append(detail) }
  let spacer = NSView()
  spacer.setContentHuggingPriority(.init(1), for: .horizontal)
  views.append(spacer)
  views += accessories
  let stack = NSStackView(views: views)
  stack.spacing = 6
  stack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 0)
  stack.heightAnchor.constraint(equalToConstant: 22).isActive = true
  return stack
}

func headerButton(_ symbol: String, _ tip: String, target: AnyObject?, action: Selector?) -> NSButton {
  let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
  let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?.withSymbolConfiguration(config) ?? NSImage()
  let button = NSButton(image: image, target: target, action: action)
  button.isBordered = false
  button.contentTintColor = Ink.secondary
  button.toolTip = tip
  button.setAccessibilityLabel(tip)
  button.widthAnchor.constraint(equalToConstant: 22).isActive = true
  return button
}

final class MenuButton: NSButton {
  init(symbol: String, tip: String, menu: NSMenu) {
    let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
    super.init(frame: .zero)
    image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?.withSymbolConfiguration(config)
    title = ""
    isBordered = false
    contentTintColor = Ink.secondary
    toolTip = tip
    self.menu = menu
    widthAnchor.constraint(equalToConstant: 22).isActive = true
  }

  required init?(coder: NSCoder) { fatalError() }

  override func mouseDown(with event: NSEvent) {
    menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
  }
}

final class Card: NSView {
  private let stack = NSStackView()

  init(_ rows: [NSView], separatorInset: CGFloat = 48) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.cornerCurve = .continuous
    layer?.backgroundColor = Ink.fill.cgColor
    layer?.borderWidth = 1
    layer?.borderColor = NSColor(white: 1, alpha: 0.06).cgColor
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 0
    pin(stack, in: self)
    set(rows, separatorInset: separatorInset)
  }

  required init?(coder: NSCoder) { fatalError() }

  func set(_ rows: [NSView], separatorInset: CGFloat = 48) {
    stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (index, row) in rows.enumerated() {
      if index > 0 { add(Hairline(inset: separatorInset)) }
      add(row)
    }
  }

  private func add(_ view: NSView) {
    stack.addArrangedSubview(view)
    view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
  }
}

final class Hairline: NSView {
  private let inset: CGFloat

  init(inset: CGFloat) {
    self.inset = inset
    super.init(frame: .zero)
    heightAnchor.constraint(equalToConstant: 1).isActive = true
  }

  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirtyRect: NSRect) {
    NSColor(white: 1, alpha: 0.07).setFill()
    NSRect(x: inset, y: 0, width: bounds.width - inset, height: 1).fill(using: .sourceOver)
  }
}

final class IconTile: NSView {
  let image = NSImageView()

  init(_ symbol: String, tint: NSColor, size: CGFloat = 28) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = size * 0.28
    layer?.cornerCurve = .continuous
    layer?.backgroundColor = tint.withAlphaComponent(0.2).cgColor
    image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: size * 0.46, weight: .semibold))
    image.contentTintColor = tint
    image.translatesAutoresizingMaskIntoConstraints = false
    addSubview(image)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: size), heightAnchor.constraint(equalToConstant: size),
      image.centerXAnchor.constraint(equalTo: centerXAnchor), image.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }
}

final class Keycap: NSView {
  init(_ text: String) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 5
    layer?.cornerCurve = .continuous
    layer?.backgroundColor = NSColor(white: 1, alpha: 0.1).cgColor
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: 11, weight: .medium)
    label.textColor = Ink.secondary
    pin(label, in: self, insets: NSEdgeInsets(top: 2, left: 6, bottom: 2, right: 6))
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)
    setAccessibilityElement(false)
  }

  required init?(coder: NSCoder) { fatalError() }
}

final class ListRow: NSButton {
  private var hovering = false { didSet { needsDisplay = true } }

  init(icon: NSView?, title: String, subtitle: String? = nil, accessory: NSView? = nil, target: AnyObject?, action: Selector?) {
    super.init(frame: .zero)
    self.title = ""
    isBordered = false
    self.target = target
    self.action = action

    let titleLabel = textLabel(title, size: 13, weight: .medium, color: Ink.primary)
    let texts = NSStackView(views: [titleLabel])
    texts.orientation = .vertical
    texts.alignment = .leading
    texts.spacing = 1
    if let subtitle {
      texts.addArrangedSubview(textLabel(subtitle, size: 11, color: Ink.secondary))
    }
    texts.setContentCompressionResistancePriority(.init(100), for: .horizontal)
    for label in texts.arrangedSubviews { label.setContentCompressionResistancePriority(.init(100), for: .horizontal) }
    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)
    spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    var views: [NSView] = []
    if let icon { views.append(icon) }
    views += [texts, spacer]
    if let accessory { views.append(accessory) }
    let row = NSStackView(views: views)
    // Stack hugging must stay below the labels' compression resistance or titles truncate with room to spare.
    row.setHuggingPriority(.init(50), for: .horizontal)
    texts.setHuggingPriority(.init(50), for: .horizontal)
    row.spacing = 10
    row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
    pin(row, in: self)
    heightAnchor.constraint(equalToConstant: subtitle == nil ? 40 : 46).isActive = true
    setAccessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
  }

  required init?(coder: NSCoder) { fatalError() }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
  }

  override func mouseEntered(with event: NSEvent) { hovering = true }
  override func mouseExited(with event: NSEvent) { hovering = false }

  override func draw(_ dirtyRect: NSRect) {
    guard hovering || isHighlighted else { return }
    NSColor(white: 1, alpha: isHighlighted ? 0.12 : 0.07).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 3), xRadius: 8, yRadius: 8).fill()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let hit = super.hitTest(point) else { return nil }
    if hit !== self, hit is NSControl, !(hit is NSTextField) { return hit }
    return self
  }
}

func cardRow(_ views: [NSView], spacing: CGFloat = 12, insets: NSEdgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)) -> NSStackView {
  let stack = NSStackView(views: views)
  stack.spacing = spacing
  stack.edgeInsets = insets
  return stack
}

final class StatTile: NSView {
  private let value = NSTextField(labelWithString: "–")
  private let unit = NSTextField(labelWithString: "")

  init(_ caption: String) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    layer?.backgroundColor = Ink.fill.cgColor
    value.font = monoFont(20, .semibold)
    value.textColor = Ink.primary
    unit.font = .systemFont(ofSize: 12, weight: .medium)
    unit.textColor = Ink.secondary
    let figure = NSStackView(views: [value, unit])
    figure.spacing = 3
    figure.alignment = .firstBaseline
    let stack = NSStackView(views: [textLabel(caption, size: 11, color: Ink.secondary), figure])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 2
    pin(stack, in: self, insets: NSEdgeInsets(top: 9, left: 12, bottom: 10, right: 8))
  }

  required init?(coder: NSCoder) { fatalError() }

  func set(_ newValue: String, _ newUnit: String) {
    if value.stringValue != newValue { value.stringValue = newValue }
    if unit.stringValue != newUnit { unit.stringValue = newUnit }
  }
}
