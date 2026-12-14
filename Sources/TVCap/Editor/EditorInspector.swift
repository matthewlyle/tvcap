import AppKit

final class EditorInspector: FlippedView {
  let palettes: [Palette?]
  private(set) var paletteSwatches: [PaletteSwatch] = []
  let style = NSSegmentedControl(labels: GradientStyle.allCases.map(\.name), trackingMode: .selectOne, target: nil, action: nil)
  let grain = NSButton(checkboxWithTitle: "Film grain", target: nil, action: nil)
  let padding = NSSlider(value: 0.11, minValue: 0.03, maxValue: 0.2, target: nil, action: nil)
  let frameStyle = NSSegmentedControl(labels: ["TV", "Rounded", "Flat"], trackingMode: .selectOne, target: nil, action: nil)
  let shape = NSSegmentedControl(labels: OutputShape.allCases.map(\.name), trackingMode: .selectOne, target: nil, action: nil)
  let exportSize = NSSegmentedControl(labels: ["Full size", "Half size"], trackingMode: .selectOne, target: nil, action: nil)
  let sizeLabel = textLabel("", size: 12, color: .secondaryLabelColor)
  let toolHint = NSTextField(wrappingLabelWithString: "")
  let deleteMark = NSButton(title: "Delete Mark", target: nil, action: nil)
  let save = SaveButton()
  let saveAs = NSButton(title: "Save As…", target: nil, action: nil)
  private(set) var colorButtons: [NSButton] = []
  var onPalette: ((Int) -> Void)?
  var onColor: ((MarkColor) -> Void)?

  init(palettes: [Palette?]) {
    self.palettes = palettes
    super.init(frame: .zero)
    let grid = NSGridView(numberOfColumns: 5, rows: 0)
    grid.rowSpacing = 8
    grid.columnSpacing = 8
    var row: [NSView] = []
    for (i, palette) in palettes.enumerated() {
      let swatch = PaletteSwatch(palette)
      swatch.tag = i
      swatch.target = self
      swatch.action = #selector(pickPalette(_:))
      paletteSwatches.append(swatch)
      row.append(swatch)
      if row.count == 5 { grid.addRow(with: row); row = [] }
    }
    if !row.isEmpty { grid.addRow(with: row + Array(repeating: NSGridCell.emptyContentView, count: 5 - row.count)) }

    let colors = NSStackView(views: MarkColor.allCases.map { color in
      let button = NSButton(title: "", target: self, action: #selector(pickColor(_:)))
      button.isBordered = false
      button.wantsLayer = true
      button.layer?.backgroundColor = color.color.cgColor
      button.layer?.cornerRadius = 11
      button.layer?.borderColor = NSColor.white.cgColor
      button.tag = color.rawValue
      button.toolTip = color.name
      button.setAccessibilityLabel("\(color.name) marks")
      button.widthAnchor.constraint(equalToConstant: 22).isActive = true
      button.heightAnchor.constraint(equalToConstant: 22).isActive = true
      colorButtons.append(button)
      return button
    })
    colors.spacing = 10
    toolHint.font = .systemFont(ofSize: 12)
    toolHint.textColor = .secondaryLabelColor
    toolHint.preferredMaxLayoutWidth = 250
    deleteMark.controlSize = .small
    for control in [style, frameStyle, shape, exportSize] { control.segmentDistribution = .fillEqually; control.controlSize = .small }
    padding.controlSize = .small
    sizeLabel.font = monoFont(12)

    func row2(_ label: String, _ view: NSView) -> NSView {
      let stack = NSStackView(views: [textLabel(label, size: 12, color: .secondaryLabelColor), view])
      stack.spacing = 10
      return stack
    }
    let spaceRow = row2("Space", padding)
    let stack = NSStackView(views: [
      sectionHeading("Background"), grid, style, grain, spaceRow,
      sectionHeading("Frame"), frameStyle,
      sectionHeading("Shape"), shape,
      sectionHeading("Marks"), colors, toolHint, deleteMark,
    ])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    for view in [spaceRow, frameStyle, shape, toolHint, deleteMark] { stack.setCustomSpacing(26, after: view) }
    toolHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    for control in [style, frameStyle, shape] as [NSView] { control.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
    ])

    saveAs.isBordered = false
    saveAs.attributedTitle = NSAttributedString(string: "Save As…", attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.85), .font: NSFont.systemFont(ofSize: 13, weight: .medium)])
    saveAs.toolTip = "Choose where to save (⇧⌘S)"
    let saveAsCapsule = glass(saveAs, radius: 17, padding: NSEdgeInsets(top: 8, left: 15, bottom: 8, right: 15))
    let saveCapsule = glass(save, radius: 17, padding: NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0))
    saveCapsule.tintColor = NSColor.white.withAlphaComponent(0.2)
    let buttons = NSStackView(views: [saveAsCapsule, saveCapsule])
    buttons.spacing = 8
    buttons.distribution = .fill
    saveAsCapsule.setContentHuggingPriority(.required, for: .horizontal)
    saveCapsule.setContentHuggingPriority(.init(1), for: .horizontal)
    save.setContentHuggingPriority(.init(1), for: .horizontal)
    let sizeRow = NSStackView(views: [exportSize])
    let footer = NSStackView(views: [Hairline(inset: 0), sectionHeading("Export"), sizeRow, sizeLabel, buttons])
    footer.orientation = .vertical
    footer.alignment = .leading
    footer.spacing = 10
    footer.setCustomSpacing(16, after: footer.arrangedSubviews[0])
    footer.setCustomSpacing(14, after: sizeLabel)
    footer.translatesAutoresizingMaskIntoConstraints = false
    addSubview(footer)
    for view in [footer.arrangedSubviews[0], sizeRow, exportSize, buttons] { view.widthAnchor.constraint(equalTo: footer.widthAnchor).isActive = true }
    NSLayoutConstraint.activate([
      footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
      footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
      footer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
      footer.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: 20),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  @objc private func pickPalette(_ sender: NSButton) { onPalette?(sender.tag) }
  @objc private func pickColor(_ sender: NSButton) { onColor?(MarkColor(rawValue: sender.tag) ?? .amber) }

  func show(color: MarkColor) {
    for button in colorButtons { button.layer?.borderWidth = button.tag == color.rawValue ? 2.5 : 0 }
  }

  func show(palette index: Int, style: GradientStyle) {
    for swatch in paletteSwatches {
      swatch.isSelected = swatch.tag == index
      swatch.style = style
    }
  }
}
