import AppKit

// MARK: - Canvas

final class EditorCanvas: NSView, NSTextFieldDelegate {
  enum Tool: Int, CaseIterable {
    case box, arrow, spotlight, text, blur, crop
    var name: String { ["Box", "Arrow", "Spotlight", "Text", "Blur", "Crop"][rawValue] }
    var symbol: String { ["rectangle", "arrow.up.right", "circle.lefthalf.filled", "textformat", "drop.halffull", "crop"][rawValue] }
    var key: String { ["b", "a", "s", "t", "r", "c"][rawValue] }
    var hint: String {
      ["Drag to draw a box.", "Drag to draw an arrow.", "Drag over what matters: the rest dims.", "Click to add a label, then type.",
       "Drag over anything private to hide it.", "Drag to crop the picture."][rawValue]
    }
    var kind: Mark.Kind? { [.box, .arrow, .spotlight, .text, .blur, nil][rawValue] }
  }

  private enum Drag {
    case draw
    case crop(anchor: CGPoint)
    case move(index: Int, start: CGPoint, original: Mark)
    case resize(index: Int, handle: Int, original: Mark)
  }

  var composition: Composition {
    didSet {
      let size = composition.layout.size
      if frame.size != size { setFrameSize(size) }
      needsDisplay = true
    }
  }
  var tool = Tool.box
  var markColor = MarkColor.amber
  var selected: Int? { didSet { needsDisplay = true; onSelect?() } }
  var onWillChange: (() -> Void)?
  var onDiscardChange: (() -> Void)?
  var onChange: (() -> Void)?
  var onSelect: (() -> Void)?

  private var pending: Mark?
  private var cropping: CGRect?
  private var drag: Drag?
  private var dragRecorded = false
  private var editor: NSTextField?
  private var editingIndex: Int?
  private var editingOriginal = ""

  init(composition: Composition) {
    self.composition = composition
    super.init(frame: CGRect(origin: .zero, size: composition.layout.size))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  private var magnification: CGFloat { enclosingScrollView?.magnification ?? 1 }

  override func draw(_ dirtyRect: NSRect) {
    composition.draw(pending: pending, cropping: cropping)
    guard let selected, composition.marks.indices.contains(selected), editingIndex != selected else { return }
    let mark = composition.marks[selected]
    let r = composition.outRect(composition.bounds(mark)).insetBy(dx: -6 / magnification, dy: -6 / magnification)
    let outline = NSBezierPath(roundedRect: r, xRadius: 4 / magnification, yRadius: 4 / magnification)
    outline.lineWidth = 1.5 / magnification
    outline.setLineDash([5 / magnification, 4 / magnification], count: 2, phase: 0)
    NSColor.white.setStroke()
    outline.stroke()
    for point in handles(for: mark) {
      let size = 10 / magnification
      let knob = NSBezierPath(ovalIn: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
      NSColor.white.setFill()
      knob.fill()
      NSColor.controlAccentColor.setStroke()
      knob.lineWidth = 1.5 / magnification
      knob.stroke()
    }
  }

  private func handles(for mark: Mark) -> [CGPoint] {
    if mark.kind == .arrow { return [composition.outPoint(mark.from), composition.outPoint(mark.to)] }
    guard mark.isRect else { return [] }
    let r = composition.outRect(mark.rect)
    return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
  }

  private func outputPoint(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

  private func willChange() {
    guard !dragRecorded else { return }
    dragRecorded = true
    onWillChange?()
  }

  override func mouseDown(with event: NSEvent) {
    endEditing()
    window?.makeFirstResponder(self)
    dragRecorded = false
    let point = outputPoint(event)
    let source = composition.sourcePoint(point, clamped: false)
    let tolerance = 8 / magnification

    if tool != .crop {
      if let selected, composition.marks.indices.contains(selected),
        let handle = handles(for: composition.marks[selected]).firstIndex(where: { hypot($0.x - point.x, $0.y - point.y) < tolerance + 4 / magnification }) {
        drag = .resize(index: selected, handle: handle, original: composition.marks[selected])
        return
      }
      if let hit = composition.hitMark(at: source, tolerance: tolerance) {
        selected = hit
        if event.clickCount == 2, composition.marks[hit].kind == .text {
          onWillChange?()
          return beginEditing(hit)
        }
        drag = .move(index: hit, start: source, original: composition.marks[hit])
        return
      }
    }
    selected = nil
    let p = composition.sourcePoint(point)
    switch tool {
    case .crop:
      cropping = CGRect(origin: p, size: .zero)
      drag = .crop(anchor: p)
    case .text:
      onWillChange?()
      composition.marks.append(Mark(kind: .text, from: p, to: p, color: markColor))
      selected = composition.marks.count - 1
      beginEditing(composition.marks.count - 1)
    default:
      pending = Mark(kind: tool.kind ?? .box, from: p, to: p, color: markColor)
      drag = .draw
    }
  }

  override func mouseDragged(with event: NSEvent) {
    let point = outputPoint(event)
    let p = composition.sourcePoint(point)
    switch drag {
    case .draw:
      pending?.to = p
    case .crop(let anchor):
      cropping = CGRect(x: min(anchor.x, p.x), y: min(anchor.y, p.y), width: abs(p.x - anchor.x), height: abs(p.y - anchor.y))
    case .move(let index, let start, let original):
      guard composition.marks.indices.contains(index) else { return drag = nil }
      willChange()
      let s = composition.sourcePoint(point, clamped: false)
      var mark = original
      mark.move(by: s.x - start.x, s.y - start.y)
      composition.marks[index] = mark
    case .resize(let index, let handle, let original):
      guard composition.marks.indices.contains(index) else { return drag = nil }
      willChange()
      var mark = original
      if mark.kind == .arrow {
        if handle == 0 { mark.from = p } else { mark.to = p }
      } else {
        let r = original.rect
        let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
        mark.from = corners[3 - handle]
        mark.to = p
      }
      composition.marks[index] = mark
    case nil: break
    }
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    defer {
      drag = nil
      pending = nil
      cropping = nil
      needsDisplay = true
    }
    switch drag {
    case .draw:
      guard let mark = pending, hypot(mark.to.x - mark.from.x, mark.to.y - mark.from.y) > 12 * composition.unit else { return }
      onWillChange?()
      composition.marks.append(mark)
      selected = composition.marks.count - 1
      onChange?()
    case .crop:
      guard let rect = cropping, rect.width > 40, rect.height > 40 else { return }
      onWillChange?()
      composition.crop = rect.integral
      onChange?()
    case .move, .resize:
      if dragRecorded { onChange?() }
    case nil: break
    }
  }

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 51, 117:  // delete, forward delete
      deleteSelected()
    case 53:  // esc
      selected = nil
    case 123, 124, 125, 126:  // arrows
      guard let selected else { return super.keyDown(with: event) }
      let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
      let d: (CGFloat, CGFloat) = [123: (-step, 0), 124: (step, 0), 125: (0, step), 126: (0, -step)][event.keyCode]!
      onWillChange?()
      composition.marks[selected].move(by: d.0, d.1)
      onChange?()
    default:
      super.keyDown(with: event)
    }
  }

  func deleteSelected() {
    guard let selected, composition.marks.indices.contains(selected) else { return NSSound.beep() }
    onWillChange?()
    composition.marks.remove(at: selected)
    self.selected = nil
    onChange?()
  }

  func recolorSelected(_ color: MarkColor) {
    guard let selected, composition.marks.indices.contains(selected) else { return }
    onWillChange?()
    composition.marks[selected].color = color
    onChange?()
  }

  // MARK: Text

  private func beginEditing(_ index: Int) {
    let mark = composition.marks[index]
    let r = composition.outRect(composition.textRect(mark))
    let field = NSTextField(string: mark.text)
    field.font = composition.textFont
    field.textColor = mark.color.ink
    field.backgroundColor = .clear
    field.drawsBackground = false
    field.isBordered = false
    field.focusRingType = .none
    field.placeholderString = "Text"
    field.delegate = self
    field.frame = CGRect(x: r.minX + 18 * composition.unit, y: r.minY + 6 * composition.unit,
                         width: max(r.width + 600 * composition.unit, 400), height: r.height - 12 * composition.unit)
    addSubview(field)
    editor = field
    editingIndex = index
    editingOriginal = mark.text
    window?.makeFirstResponder(field)
    needsDisplay = true
  }

  var isEditingText: Bool { editor != nil }

  func controlTextDidChange(_ notification: Notification) {
    guard let editingIndex, let editor else { return }
    composition.marks[editingIndex].text = editor.stringValue
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    if selector == #selector(NSResponder.insertNewline(_:)) || selector == #selector(NSResponder.cancelOperation(_:)) {
      endEditing()
      return true
    }
    return false
  }

  func controlTextDidEndEditing(_ notification: Notification) { endEditing() }

  func endEditing() {
    guard let editor, let index = editingIndex else { return }
    self.editor = nil
    editingIndex = nil
    editor.removeFromSuperview()
    if composition.marks.indices.contains(index) {
      composition.marks[index].text = editor.stringValue.trimmingCharacters(in: .whitespaces)
      let unchanged = composition.marks[index].text == editingOriginal
      if composition.marks[index].text.isEmpty {
        composition.marks.remove(at: index)
        selected = nil
      }
      if unchanged { onDiscardChange?() }
    }
    window?.makeFirstResponder(self)
    onChange?()
    needsDisplay = true
  }
}

final class CenteringClipView: NSClipView {
  override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
    var rect = super.constrainBoundsRect(proposed)
    guard let document = documentView else { return rect }
    if rect.width > document.frame.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
    if rect.height > document.frame.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
    return rect
  }
}
