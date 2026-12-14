import AppKit

let size: CGFloat = 1024
let out = URL(fileURLWithPath: CommandLine.arguments[1])

func layer(_ name: String, _ draw: @escaping () -> Void) {
  let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in draw(); return true }
  let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
  try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

layer("tv.png") {
  let config = NSImage.SymbolConfiguration(pointSize: 440, weight: .bold).applying(.init(paletteColors: [.white]))
  if let glyph = NSImage(systemSymbolName: "tv", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let s = glyph.size
    glyph.draw(in: NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2 + 30, width: s.width, height: s.height))
  }
}

layer("dot.png") {
  NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1).setFill()
  NSBezierPath(ovalIn: NSRect(x: 412, y: 482, width: 200, height: 200)).fill()
}
