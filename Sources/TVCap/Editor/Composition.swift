import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Model

enum MarkColor: Int, CaseIterable {
  case amber, red, blue, green, white
  var color: NSColor {
    switch self {
    case .amber: accent
    case .red: NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
    case .blue: NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 1)
    case .green: NSColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)
    case .white: .white
    }
  }
  var ink: NSColor { self == .amber || self == .white ? .black : .white }
  var name: String { ["Amber", "Red", "Blue", "Green", "White"][rawValue] }
}

struct Mark {
  enum Kind { case box, arrow, spotlight, text, blur }
  var kind: Kind
  var from: CGPoint
  var to: CGPoint
  var color = MarkColor.amber
  var text = ""
  var rect: CGRect { CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y)) }
  var isRect: Bool { kind == .box || kind == .spotlight || kind == .blur }

  mutating func move(by dx: CGFloat, _ dy: CGFloat) {
    from.x += dx; from.y += dy; to.x += dx; to.y += dy
  }
}

enum FrameStyle: Int { case tv, rounded, flat }

enum OutputShape: Int, CaseIterable {
  case original, wide, standard, square
  var name: String { ["Original", "16:9", "4:3", "1:1"][rawValue] }
  var ratio: CGFloat? { [nil, 16.0 / 9, 4.0 / 3, 1][rawValue] }
}

struct Composition {
  private(set) var source: CGImage
  private(set) var frameID = Composition.newFrameID()
  var crop: CGRect
  var palette: Palette?
  var style = GradientStyle.mesh
  var grain = true
  var frame = FrameStyle.tv
  var padding: CGFloat = 0.11
  var shape = OutputShape.original
  var marks: [Mark] = []

  init(source: CGImage) {
    self.source = source
    crop = CGRect(x: 0, y: 0, width: source.width, height: source.height)
  }

  var hasBackdrop: Bool { palette != nil }
  var unit: CGFloat { max(crop.width, crop.height) / 1920 }

  var layout: (size: CGSize, frame: CGRect, screen: CGRect) {
    let bezel = frame == .tv ? max((crop.width * 0.011).rounded(), 6) : 0
    let pad = hasBackdrop ? (max(crop.width, crop.height) * padding).rounded() : 0
    let body = CGSize(width: crop.width + bezel * 2, height: crop.height + bezel * 2)
    var size = CGSize(width: body.width + pad * 2, height: body.height + pad * 2)
    if hasBackdrop, let ratio = shape.ratio {
      if size.width / size.height < ratio { size.width = (size.height * ratio).rounded() } else { size.height = (size.width / ratio).rounded() }
    }
    let frameRect = CGRect(x: ((size.width - body.width) / 2).rounded(), y: ((size.height - body.height) / 2).rounded(), width: body.width, height: body.height)
    return (size, frameRect, frameRect.insetBy(dx: bezel, dy: bezel))
  }

  func outPoint(_ p: CGPoint) -> CGPoint {
    let s = layout.screen
    return CGPoint(x: s.minX + (p.x - crop.minX), y: s.minY + (p.y - crop.minY))
  }

  func outRect(_ r: CGRect) -> CGRect { CGRect(origin: outPoint(r.origin), size: r.size) }

  func sourcePoint(_ p: CGPoint, clamped: Bool = true) -> CGPoint {
    let s = layout.screen
    let x = p.x - s.minX + crop.minX, y = p.y - s.minY + crop.minY
    guard clamped else { return CGPoint(x: x, y: y) }
    return CGPoint(x: min(max(x, crop.minX), crop.maxX), y: min(max(y, crop.minY), crop.maxY))
  }

  // MARK: Mark geometry

  var textFont: NSFont {
    let base = NSFont.systemFont(ofSize: 40 * unit, weight: .semibold)
    return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 40 * unit) ?? base
  }

  func textRect(_ mark: Mark) -> CGRect {
    let size = (mark.text.isEmpty ? "Text" : mark.text).size(withAttributes: [.font: textFont])
    let w = size.width + 36 * unit, h = size.height + 18 * unit
    return CGRect(x: mark.from.x, y: mark.from.y - h / 2, width: w, height: h)
  }

  func bounds(_ mark: Mark) -> CGRect {
    switch mark.kind {
    case .box, .spotlight, .blur, .arrow: return mark.rect
    case .text: return textRect(mark)
    }
  }

  func hitMark(at p: CGPoint, tolerance t: CGFloat) -> Int? {
    for i in marks.indices.reversed() {
      let mark = marks[i]
      switch mark.kind {
      case .box:
        if mark.rect.insetBy(dx: -t, dy: -t).contains(p), !mark.rect.insetBy(dx: t, dy: t).contains(p) { return i }
      case .arrow:
        if distance(p, toSegment: mark.from, mark.to) < t + 4 * unit { return i }
      default:
        if bounds(mark).insetBy(dx: -t, dy: -t).contains(p) { return i }
      }
    }
    return nil
  }

  private func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let length = dx * dx + dy * dy
    let t = length == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1)
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
  }

  // MARK: Drawing

  private static let frameIDLock = NSLock()
  private static var lastFrameID = 0

  static func newFrameID() -> Int {
    frameIDLock.lock()
    defer { frameIDLock.unlock() }
    lastFrameID += 1
    return lastFrameID
  }

  mutating func setFrame(_ image: CGImage) {
    source = image
    frameID = Self.newFrameID()
  }

  private static let underCache: NSCache<NSString, CGImage> = { let cache = NSCache<NSString, CGImage>(); cache.countLimit = 4; return cache }()

  private var underKey: String {
    "\(palette?.name ?? "-")|\(palette.map { "\($0.colors.map { [$0.l, $0.a, $0.b] })" } ?? "")|\(style.rawValue)|\(grain)|\(frame.rawValue)|\(padding)|\(shape.rawValue)|\(crop.size)"
  }

  private func underImage() -> CGImage? {
    let key = underKey as NSString
    if let image = Self.underCache.object(forKey: key) { return image }
    let size = layout.size
    let width = Int(size.width.rounded()), height = Int(size.height.rounded())
    guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    drawUnder()
    NSGraphicsContext.restoreGraphicsState()
    guard let image = context.makeImage() else { return nil }
    Self.underCache.setObject(image, forKey: key)
    return image
  }

  private var radii: (outer: CGFloat, screen: CGFloat) {
    let u = unit
    let outer: CGFloat = frame == .tv ? 16 * u : (frame == .rounded && hasBackdrop ? 22 * u : 0)
    return (outer, frame == .tv ? 3 * u : outer)
  }

  func draw(pending: Mark? = nil, cropping: CGRect? = nil) {
    let (size, _, screen) = layout
    let u = unit
    if let under = underImage() {
      NSImage(cgImage: under, size: size).draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    } else {
      drawUnder()
    }
    let screenRadius = radii.screen
    drawPicture(pending: pending, screen: screen, radius: screenRadius, unit: u)
    drawCropping(cropping, screen: screen, unit: u)
  }

  private func drawUnder() {
    let (size, frameRect, screen) = layout
    let u = unit
    if let palette, let backdrop = GradientRenderer.image(palette, style: style, size: size, grain: grain) {
      NSImage(cgImage: backdrop, size: size).draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    }

    let outerRadius = radii.outer
    let body = NSBezierPath(roundedRect: frameRect, xRadius: outerRadius, yRadius: outerRadius)

    if hasBackdrop {
      for (blur, offset, alpha) in [(70 * u, 34 * u, 0.32), (14 * u, 6 * u, 0.28)] {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = NSSize(width: 0, height: -offset)
        shadow.set()
        NSColor.black.setFill()
        body.fill()
        NSGraphicsContext.restoreGraphicsState()
      }
    }

    if frame == .tv { drawTV(frameRect, screen: screen, radius: outerRadius, unit: u) }
  }

  private func drawPicture(pending: Mark?, screen: CGRect, radius screenRadius: CGFloat, unit u: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: screen, xRadius: screenRadius, yRadius: screenRadius).addClip()
    if let cropped = source.cropping(to: crop) {
      NSImage(cgImage: cropped, size: crop.size).draw(in: screen, from: .zero, operation: .copy, fraction: 1, respectFlipped: true,
                                                     hints: [.interpolation: NSImageInterpolation.high])
    }
    var all = marks
    if let pending { all.append(pending) }
    for mark in all where mark.kind == .blur { drawBlur(mark) }
    let spots = all.filter { $0.kind == .spotlight && $0.rect.width > 2 }
    if !spots.isEmpty {
      let dim = NSBezierPath(rect: screen)
      for spot in spots { dim.append(NSBezierPath(roundedRect: outRect(spot.rect), xRadius: 14 * u, yRadius: 14 * u)) }
      dim.windingRule = .evenOdd
      NSColor.black.withAlphaComponent(0.62).setFill()
      dim.fill()
    }
    for mark in all where mark.kind != .spotlight && mark.kind != .blur { drawMark(mark) }
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawCropping(_ cropping: CGRect?, screen: CGRect, unit u: CGFloat) {
    if let cropping {
      let r = outRect(cropping)
      let outside = NSBezierPath(rect: screen)
      outside.append(NSBezierPath(rect: r))
      outside.windingRule = .evenOdd
      NSColor.black.withAlphaComponent(0.55).setFill()
      outside.fill()
      NSColor.white.setStroke()
      let line = NSBezierPath(rect: r)
      line.lineWidth = 2 * u
      line.setLineDash([8 * u, 6 * u], count: 2, phase: 0)
      line.stroke()
    }
  }

  private func drawTV(_ rect: CGRect, screen: CGRect, radius: CGFloat, unit u: CGFloat) {
    let body = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(colors: [NSColor(white: 0.21, alpha: 1), NSColor(white: 0.10, alpha: 1), NSColor(white: 0.06, alpha: 1)],
               atLocations: [0, 0.45, 1], colorSpace: .sRGB)?.draw(in: body, angle: 90)
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    let rim = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75 * u, dy: 0.75 * u), xRadius: radius, yRadius: radius)
    rim.lineWidth = 1.5 * u
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.32), NSColor.white.withAlphaComponent(0.05), NSColor.white.withAlphaComponent(0.12)],
               atLocations: [0, 0.5, 1], colorSpace: .sRGB).map { gradient in
      // NSBezierPath can't stroke with a gradient.
      NSGraphicsContext.saveGraphicsState()
      let outline = rim.copy() as! NSBezierPath
      let cg = NSGraphicsContext.current!.cgContext
      cg.addPath(outline.cgPathCompat)
      cg.setLineWidth(1.5 * u)
      cg.replacePathWithStrokedPath()
      cg.clip()
      gradient.draw(in: rect, angle: 90)
      NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSColor.black.setStroke()
    let glassEdge = NSBezierPath(roundedRect: screen.insetBy(dx: -1 * u, dy: -1 * u), xRadius: 4 * u, yRadius: 4 * u)
    glassEdge.lineWidth = 2 * u
    glassEdge.stroke()
  }

  private func drawMark(_ mark: Mark) {
    let u = unit, width = 7 * u
    let outline = NSColor.black.withAlphaComponent(0.35)
    let color = mark.color.color
    switch mark.kind {
    case .box:
      let r = outRect(mark.rect)
      guard r.width > 2, r.height > 2 else { return }
      let path = NSBezierPath(roundedRect: r, xRadius: 10 * u, yRadius: 10 * u)
      path.lineWidth = width + 4 * u
      outline.setStroke()
      path.stroke()
      path.lineWidth = width
      color.setStroke()
      path.stroke()
    case .arrow:
      let a = outPoint(mark.from), b = outPoint(mark.to)
      let length = hypot(b.x - a.x, b.y - a.y)
      guard length > 8 * u else { return }
      let angle = atan2(b.y - a.y, b.x - a.x)
      let head = min(46 * u, length * 0.5)
      let back = CGPoint(x: b.x - cos(angle) * head * 0.8, y: b.y - sin(angle) * head * 0.8)
      let shaft = NSBezierPath()
      shaft.move(to: a)
      shaft.line(to: back)
      shaft.lineCapStyle = .round
      let tip = NSBezierPath()
      tip.move(to: b)
      tip.line(to: CGPoint(x: b.x - cos(angle - 0.45) * head, y: b.y - sin(angle - 0.45) * head))
      tip.line(to: CGPoint(x: b.x - cos(angle + 0.45) * head, y: b.y - sin(angle + 0.45) * head))
      tip.close()
      tip.lineJoinStyle = .round
      for (stroke, extra) in [(outline, 4 * u), (color, 0)] {
        stroke.set()
        shaft.lineWidth = width + extra
        shaft.stroke()
        tip.lineWidth = extra + 1
        tip.stroke()
        if extra == 0 { tip.fill() }
      }
    case .text:
      let r = outRect(textRect(mark))
      drawShadowed(blur: 10 * u, offset: 3 * u) {
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
      }
      let text = mark.text.isEmpty ? "Text" : mark.text
      let attributes: [NSAttributedString.Key: Any] = [.font: textFont, .foregroundColor: mark.color.ink.withAlphaComponent(mark.text.isEmpty ? 0.45 : 1)]
      let size = text.size(withAttributes: attributes)
      text.draw(at: CGPoint(x: r.minX + 18 * u, y: r.midY - size.height / 2), withAttributes: attributes)
    case .spotlight, .blur: break
    }
  }

  private func drawShadowed(blur: CGFloat, offset: CGFloat, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: -offset)
    shadow.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
  }

  private static let blurCache: NSCache<NSString, CGImage> = { let cache = NSCache<NSString, CGImage>(); cache.countLimit = 24; return cache }()
  private static let ciContext = CIContext()

  private func drawBlur(_ mark: Mark) {
    let rect = mark.rect.integral.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
    guard rect.width > 4, rect.height > 4 else { return }
    let key = "\(frameID)|\(rect)|\(unit)" as NSString
    var image = Self.blurCache.object(forKey: key)
    if image == nil, let piece = source.cropping(to: rect) {
      let input = CIImage(cgImage: piece)
      let pixellate = CIFilter.pixellate()
      pixellate.inputImage = input.clampedToExtent()
      pixellate.scale = Float(26 * unit)
      pixellate.center = CGPoint(x: input.extent.midX, y: input.extent.midY)
      let soften = CIFilter.gaussianBlur()
      soften.inputImage = pixellate.outputImage?.clampedToExtent()
      soften.radius = Float(9 * unit)
      if let output = soften.outputImage?.cropped(to: input.extent) {
        image = Self.ciContext.createCGImage(output, from: input.extent)
        if let image { Self.blurCache.setObject(image, forKey: key) }
      }
    }
    if let image {
      NSImage(cgImage: image, size: rect.size).draw(in: outRect(rect), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    }
  }

  func render(scale: CGFloat = 1) -> CGImage? {
    let size = layout.size
    let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
    guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    draw(in: context, height: height, scale: scale)
    return context.makeImage()
  }

  func draw(in context: CGContext, height: Int, scale: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    context.saveGState()
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: scale, y: -scale)
    context.interpolationQuality = .high
    draw()
    context.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
  }
}

extension NSBezierPath {
  var cgPathCompat: CGPath {
    let path = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<elementCount {
      switch element(at: i, associatedPoints: &points) {
      case .moveTo: path.move(to: points[0])
      case .lineTo: path.addLine(to: points[0])
      case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
      case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
      case .closePath: path.closeSubpath()
      @unknown default: break
      }
    }
    return path
  }
}
