import AppKit

struct OKLab {
  var l, a, b: Double

  init(l: Double, a: Double, b: Double) { (self.l, self.a, self.b) = (l, a, b) }

  init(_ color: NSColor) {
    let c = color.usingColorSpace(.sRGB) ?? .black
    func linear(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let r = linear(c.redComponent), g = linear(c.greenComponent), b = linear(c.blueComponent)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    self.init(l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
              a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
              b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
  }

  init(lightness: Double, chroma: Double, hue: Double) {
    self.init(l: lightness, a: chroma * cos(hue), b: chroma * sin(hue))
  }

  var chroma: Double { hypot(a, b) }
  var hue: Double { atan2(b, a) }

  var srgb: (r: Double, g: Double, b: Double) {
    let l_ = l + 0.3963377774 * a + 0.2158037573 * b
    let m_ = l - 0.1055613458 * a - 0.0638541728 * b
    let s_ = l - 0.0894841775 * a - 1.2914855480 * b
    let L = l_ * l_ * l_, M = m_ * m_ * m_, S = s_ * s_ * s_
    func encode(_ v: Double) -> Double { let v = min(max(v, 0), 1); return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
    return (encode(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S),
            encode(-1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S),
            encode(-0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S))
  }

  var color: NSColor { let c = srgb; return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }

  static func + (x: OKLab, y: OKLab) -> OKLab { OKLab(l: x.l + y.l, a: x.a + y.a, b: x.b + y.b) }
  static func * (x: OKLab, k: Double) -> OKLab { OKLab(l: x.l * k, a: x.a * k, b: x.b * k) }
  func mixed(with other: OKLab, _ t: Double) -> OKLab { self * (1 - t) + other * t }
}

struct Palette: Equatable {
  let name: String
  let colors: [OKLab]

  static func == (x: Palette, y: Palette) -> Bool { x.name == y.name }

  init(_ name: String, _ hex: [UInt32]) {
    self.name = name
    colors = hex.map { OKLab(NSColor(srgbRed: CGFloat($0 >> 16 & 255) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)) }
  }

  init(name: String, colors: [OKLab]) { (self.name, self.colors) = (name, colors) }

  static let presets: [Palette] = [
    Palette("Graphite", [0x3A_41_50, 0x1D_20_27, 0x15_17_1C, 0x2C_31_3B]),
    Palette("Ember", [0xF7_B7_33, 0xE9_64_43, 0x6A_30_93, 0xFC_4A_1A]),
    Palette("Lagoon", [0x1C_B5_E0, 0x2C_53_64, 0x0F_20_27, 0x00_00_46]),
    Palette("Aurora", [0x73_E2_A7, 0x1C_7C_54, 0x3A_50_6B, 0x0B_13_2B]),
    Palette("Dusk", [0xDA_AE_51, 0xD5_33_69, 0x75_97_DE, 0x2B_10_55]),
    Palette("Orchid", [0xF8_9C_FA, 0x9B_5D_E5, 0x52_3F_C8, 0x1E_1B_4B]),
    Palette("Mist", [0xF5_F7_FA, 0xCF_DE_F3, 0xE0_EA_FC, 0xC3_CF_E2]),
  ]

  static func auto(from image: CGImage) -> Palette {
    let columns = 12, rows = 7
    var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
    guard let context = CGContext(data: &pixels, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
      return presets[0]
    }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
    let cells = (0..<(columns * rows)).map { i in
      OKLab(NSColor(srgbRed: CGFloat(pixels[i * 4]) / 255, green: CGFloat(pixels[i * 4 + 1]) / 255, blue: CGFloat(pixels[i * 4 + 2]) / 255, alpha: 1))
    }
    var bins = [(weight: Double, a: Double, b: Double, chroma: Double)](repeating: (0, 0, 0, 0), count: 12)
    for cell in cells where cell.chroma > 0.03 {
      let bin = Int(((cell.hue + .pi) / (2 * .pi) * 12).rounded(.down)) % 12
      bins[bin].weight += cell.chroma
      bins[bin].a += cell.a
      bins[bin].b += cell.b
      bins[bin].chroma = max(bins[bin].chroma, cell.chroma)
    }
    guard let best = bins.max(by: { $0.weight < $1.weight }), best.weight > 0.1 else { return presets[0] }
    let hue = atan2(best.b, best.a), chroma = min(max(best.chroma * 1.1, 0.08), 0.16)
    func tone(_ shift: Double, _ lightness: Double, _ richness: Double) -> OKLab {
      OKLab(lightness: lightness, chroma: chroma * richness, hue: hue + shift * .pi / 180)
    }
    return Palette(name: "Auto", colors: [tone(-18, 0.72, 0.9), tone(22, 0.56, 1), tone(-34, 0.42, 0.95), tone(10, 0.30, 0.85)])
  }
}

enum GradientStyle: Int, CaseIterable {
  case mesh, glow, linear
  var name: String { ["Mesh", "Glow", "Linear"][rawValue] }
}

enum GradientRenderer {
  private static let cache: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.countLimit = 3
    return cache
  }()

  static func image(_ palette: Palette, style: GradientStyle, size: CGSize, grain: Bool) -> CGImage? {
    let width = max(Int(size.width.rounded()), 1), height = max(Int(size.height.rounded()), 1)
    let key = "\(palette.name)|\(palette.colors.map { String(format: "%.3f,%.3f,%.3f;", $0.l, $0.a, $0.b) }.joined())|\(style.rawValue)|\(width)x\(height)|\(grain)" as NSString
    if let hit = cache.object(forKey: key) { return hit }
    guard let field = field(palette, style: style, width: max(width / 6, 16), height: max(height / 6, 16)),
      let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.interpolationQuality = .high
    context.draw(field, in: CGRect(x: 0, y: 0, width: width, height: height))
    if grain, width > 64, let noise = noiseTile {
      context.setBlendMode(.overlay)
      context.setAlpha(0.09)
      context.draw(noise, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
    }
    guard let image = context.makeImage() else { return nil }
    cache.setObject(image, forKey: key)
    return image
  }

  private static func field(_ palette: Palette, style: GradientStyle, width: Int, height: Int) -> CGImage? {
    let aspect = Double(width) / Double(height)
    let colors = palette.colors
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        let u = (Double(x) + 0.5) / Double(width), v = (Double(y) + 0.5) / Double(height)
        let c: OKLab
        switch style {
        case .mesh: c = mesh(colors, u, v, aspect)
        case .glow: c = glow(colors, u, v, aspect)
        case .linear: c = linear(colors, u, v, aspect)
        }
        let rgb = c.srgb, i = (y * width + x) * 4
        pixels[i] = UInt8((rgb.r * 255).rounded())
        pixels[i + 1] = UInt8((rgb.g * 255).rounded())
        pixels[i + 2] = UInt8((rgb.b * 255).rounded())
      }
    }
    let data = CFDataCreate(nil, pixels, pixels.count)!
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: data)!,
                   decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }

  private static func mesh(_ colors: [OKLab], _ u: Double, _ v: Double, _ aspect: Double) -> OKLab {
    let anchors: [(Double, Double)] = [(0.08, 0.12), (0.94, 0.06), (0.10, 0.92), (0.90, 0.88)]
    let wu = u + 0.07 * sin(v * 3.3 + 1.7) + 0.03 * sin(v * 7.1 + 0.3)
    let wv = v + 0.07 * sin(u * 2.9 + 0.4) + 0.03 * sin(u * 6.3 + 2.1)
    var total = OKLab(l: 0, a: 0, b: 0), weights = 0.0
    for (i, anchor) in anchors.enumerated() {
      let dx = (wu - anchor.0) * aspect, dy = wv - anchor.1
      let w = 1 / pow(dx * dx + dy * dy + 0.004, 1.6)
      total = total + colors[i % colors.count] * w
      weights += w
    }
    return total * (1 / weights)
  }

  private static func glow(_ colors: [OKLab], _ u: Double, _ v: Double, _ aspect: Double) -> OKLab {
    let light = colors.max { $0.chroma * $0.l < $1.chroma * $1.l } ?? colors[0]
    let second = colors.first { abs(remainder($0.hue - light.hue, 2 * .pi)) > 0.5 && $0.chroma > 0.03 } ?? colors[1 % colors.count]
    let ground = OKLab(lightness: min(colors.map(\.l).min() ?? 0.2, 0.22) * 0.85, chroma: light.chroma * 0.4, hue: light.hue)
    let dx = (u - 0.5) * aspect / 1.15, dy = (v - 0.56) / 0.85
    let main = exp(-(dx * dx + dy * dy) / 0.42)
    let cx = (u - 0.12) * aspect, cy = v - 0.02
    let corner = 0.55 * exp(-(cx * cx + cy * cy) / 0.12)
    let lit = OKLab(lightness: min(light.l, 0.7), chroma: light.chroma, hue: light.hue)
    return ground.mixed(with: lit, main * 0.92).mixed(with: second, corner * (1 - main))
  }

  private static func linear(_ colors: [OKLab], _ u: Double, _ v: Double, _ aspect: Double) -> OKLab {
    let angle = 0.6
    let t = min(max((u * aspect * cos(angle) + v * sin(angle)) / (aspect * cos(angle) + sin(angle)), 0), 1)
    let stops = [colors[0], colors[1 % colors.count], colors[3 % colors.count]]
    let scaled = t * Double(stops.count - 1)
    let i = min(Int(scaled), stops.count - 2)
    let f = scaled - Double(i)
    let eased = f * f * f * (f * (f * 6 - 15) + 10)
    return stops[i].mixed(with: stops[i + 1], eased)
  }

  private static let noiseTile: CGImage? = {
    var generator = SystemRandomNumberGenerator()
    var bytes = [UInt8](repeating: 0, count: 256 * 256)
    for i in bytes.indices {
      let n = (Int(UInt8.random(in: 0...255, using: &generator)) + Int(UInt8.random(in: 0...255, using: &generator))) / 2
      bytes[i] = UInt8(n)
    }
    let data = CFDataCreate(nil, bytes, bytes.count)!
    return CGImage(width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 256, space: CGColorSpaceCreateDeviceGray(),
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: CGDataProvider(data: data)!,
                   decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }()
}
