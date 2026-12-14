import AppKit

final class PaletteSwatch: NSButton {
  let palette: Palette?
  var isSelected = false { didSet { needsDisplay = true } }
  var style = GradientStyle.mesh { didSet { needsDisplay = true } }

  init(_ palette: Palette?) {
    self.palette = palette
    super.init(frame: .zero)
    title = ""
    isBordered = false
    toolTip = palette?.name ?? "None"
    setAccessibilityLabel("\(palette?.name ?? "No") background")
    widthAnchor.constraint(equalToConstant: 42).isActive = true
    heightAnchor.constraint(equalToConstant: 42).isActive = true
  }

  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirtyRect: NSRect) {
    let tile = bounds.insetBy(dx: 4, dy: 4)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 9, yRadius: 9)
    if let palette, let image = GradientRenderer.image(palette, style: style, size: CGSize(width: 68, height: 68), grain: false) {
      NSGraphicsContext.saveGraphicsState()
      shape.addClip()
      NSImage(cgImage: image, size: tile.size).draw(in: tile)
      NSGraphicsContext.restoreGraphicsState()
    } else {
      NSColor(white: 0.22, alpha: 1).setFill()
      shape.fill()
      NSColor.white.withAlphaComponent(0.6).setStroke()
      let slash = NSBezierPath()
      slash.move(to: NSPoint(x: tile.minX + 9, y: tile.maxY - 9))
      slash.line(to: NSPoint(x: tile.maxX - 9, y: tile.minY + 9))
      slash.lineWidth = 1.5
      slash.stroke()
    }
    if palette?.name == "Auto" {
      let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold).applying(.init(paletteColors: [.white]))
      if let wand = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        wand.draw(in: NSRect(x: tile.midX - wand.size.width / 2, y: tile.midY - wand.size.height / 2, width: wand.size.width, height: wand.size.height))
      }
    }
    let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12)
    ring.lineWidth = 2
    (isSelected ? accent : NSColor.white.withAlphaComponent(0.12)).setStroke()
    ring.stroke()
  }
}
