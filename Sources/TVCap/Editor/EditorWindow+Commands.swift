import AppKit

// MARK: - Commands

extension EditorWindow {
  static var front: EditorWindow? { open.first { $0.window?.isKeyWindow == true } ?? open.last }

  func cover(_ frame: NSRect) {
    window?.setFrame(frame, display: true)
    zoomToFit()
  }

  func run(_ words: [String], _ respond: @escaping (String) -> Void) {
    switch words.first {
    case "trim" where words.count == 3:
      guard let video else { return respond("error trim is for a recording") }
      guard let from = Double(words[1]), let to = Double(words[2]), from >= 0, to <= video.duration + 0.05, to - from >= 0.2 else {
        return respond(String(format: "error editor trim <start> <end>, in seconds, within 0 and %.1f", video.duration))
      }
      record()
      (video.start, video.end) = (from, min(to, video.duration))
      (trimBar.start, trimBar.end) = (video.start, video.end)
      scrub(to: from)
      updateSize()
      respond("ok")
    case "play":
      guard video != nil else { return respond("error play is for a recording") }
      togglePlay()
      respond("ok")
    case "save" where video != nil:
      guard !exporting else { return respond("error already exporting") }
      let target = url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + " edited.mov")
      exportDone = { error in
        respond(error.map { $0 is CancellationError ? "error the editor closed before the export finished" : "error \($0.localizedDescription)" } ?? "ok \(target.path)")
      }
      exportVideo(to: target)
    default:
      respond(run(words))
    }
  }

  private func run(_ words: [String]) -> String {
    let numbers = words.dropFirst().prefix(4).compactMap { Double($0) }.map { CGFloat($0) }
    func colour(at index: Int) -> MarkColor {
      guard words.count > index else { return canvas.markColor }
      return MarkColor.allCases.first { $0.name.lowercased() == words[index].lowercased() } ?? canvas.markColor
    }
    let size = CGSize(width: canvas.composition.source.width, height: canvas.composition.source.height)
    func inside(_ x: CGFloat, _ y: CGFloat) -> Bool { x.isFinite && y.isFinite && x >= 0 && y >= 0 && x <= size.width && y <= size.height }
    let outside = "error positions are in the capture's own pixels: 0 to \(Int(size.width)) across, 0 to \(Int(size.height)) down"
    func add(_ mark: Mark) -> String {
      apply { $0.marks.append(mark) }
      canvas.selected = nil
      return "ok"
    }
    switch words.first {
    case "backdrop" where words.count > 1:
      let name = words[1].lowercased()
      if name == "none" { apply { $0.palette = nil }; return "ok" }
      guard let palette = inspector.palettes.compactMap({ $0 }).first(where: { $0.name.lowercased() == name }) else {
        return "error backdrops: none " + inspector.palettes.compactMap { $0?.name.lowercased() }.joined(separator: " ")
      }
      apply { $0.palette = palette }
      return "ok"
    case "frame" where words.count > 1:
      guard let style = ["tv": FrameStyle.tv, "rounded": .rounded, "flat": .flat][words[1].lowercased()] else { return "error frames: tv rounded flat" }
      apply { $0.frame = style }
      return "ok"
    case "box" where numbers.count == 4, "arrow" where numbers.count == 4, "spotlight" where numbers.count == 4, "blur" where numbers.count == 4:
      guard inside(numbers[0], numbers[1]), inside(numbers[2], numbers[3]), hypot(numbers[2] - numbers[0], numbers[3] - numbers[1]) >= 4 else { return outside }
      let kinds: [String: Mark.Kind] = ["box": .box, "arrow": .arrow, "spotlight": .spotlight, "blur": .blur]
      return add(Mark(kind: kinds[words[0]] ?? .box, from: CGPoint(x: numbers[0], y: numbers[1]), to: CGPoint(x: numbers[2], y: numbers[3]), color: colour(at: 5)))
    case "label" where words.count > 3:
      guard let x = Double(words[1]), let y = Double(words[2]) else { return "error editor label x y text" }
      guard inside(CGFloat(x), CGFloat(y)) else { return outside }
      return add(Mark(kind: .text, from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y), color: canvas.markColor, text: words.dropFirst(3).joined(separator: " ")))
    case "undo":
      undo()
      return "ok"
    case "save":
      let target = url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + " edited.png")
      try? FileManager.default.removeItem(at: target)
      write(to: target, quietly: true)
      return FileManager.default.fileExists(atPath: target.path) ? "ok \(target.path)" : "error couldn't save \(target.path)"
    case "close":
      window?.performClose(nil)
      return "ok"
    default:
      return "error editor backdrop <name|none> | frame tv|rounded|flat | box|arrow|spotlight|blur x1 y1 x2 y2 [colour] | label x y text | trim start end | play | undo | save | close"
    }
  }
}
