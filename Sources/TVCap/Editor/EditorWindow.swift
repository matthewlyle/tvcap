import AppKit
import AVFoundation

// MARK: - Window

private extension NSToolbarItem.Identifier {
  static let editUndo = Self("editor.undo"), editRedo = Self("editor.redo"), editTools = Self("editor.tools")
  static let editCopy = Self("editor.copy"), editShare = Self("editor.share")
}

final class EditorWindow: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSSharingServicePickerToolbarItemDelegate {
  static var open: [EditorWindow] = []
  let url: URL
  let canvas: EditorCanvas
  private let scroll = NSScrollView()
  let inspector: EditorInspector
  private var inspectorItem: NSSplitViewItem!
  private let tools = NSSegmentedControl()
  private struct Step {
    var composition: Composition
    var start = 0.0, end = 0.0
  }
  private var undoStack: [Step] = []
  private var redoStack: [Step] = []
  private var now: Step { Step(composition: canvas.composition, start: video?.start ?? 0, end: video?.end ?? 0) }
  private var fitting = true
  private var keyMonitor: Any?
  private let defaults = UserDefaults.standard
  let video: VideoClip?
  let trimBar = TrimBar()
  private let playButton = NSButton()
  private let timeLabel = NSTextField(labelWithString: "0:00.0")
  private var displayLink: CADisplayLink?
  private var seeking = false
  private var pendingSeek: Double?
  private(set) var exporting = false
  var exportDone: ((Error?) -> Void)?
  private var exportStop: ExportStop?

  static func show(_ url: URL, covering frame: NSRect? = nil, _ done: @escaping (Bool) -> Void) {
    if VideoClip.isVideo(url) {
      guard FileManager.default.fileExists(atPath: url.path) else { return done(false) }
      return VideoClip.load(url) { clip, image in
        guard let clip, let image else { return done(false) }
        present(EditorWindow(url: url, image: image, video: clip), covering: frame)
        done(true)
      }
    }
    guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return done(false) }
    present(EditorWindow(url: url, image: image), covering: frame)
    done(true)
  }

  private static func present(_ controller: EditorWindow, covering frame: NSRect?) {
    open.append(controller)
    controller.showWindow(nil)
    controller.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    if let frame { controller.cover(frame) } else { controller.zoomToFit() }
  }

  init(url: URL, image: CGImage, video: VideoClip? = nil) {
    self.url = url
    self.video = video
    let auto = Palette.auto(from: image)
    let palettes: [Palette?] = [nil, auto] + Palette.presets
    inspector = EditorInspector(palettes: palettes)

    var composition = Composition(source: image)
    let paletteName = UserDefaults.standard.string(forKey: "editor.palette") ?? "Auto"
    composition.palette = paletteName == "None" ? nil : (palettes.compactMap { $0 }.first { $0.name == paletteName } ?? auto)
    composition.style = GradientStyle(rawValue: UserDefaults.standard.integer(forKey: "editor.style")) ?? .mesh
    composition.grain = UserDefaults.standard.object(forKey: "editor.grain") as? Bool ?? true
    composition.frame = FrameStyle(rawValue: UserDefaults.standard.integer(forKey: "editor.frame")) ?? .tv
    composition.shape = OutputShape(rawValue: UserDefaults.standard.integer(forKey: "editor.shape")) ?? .original
    if let padding = UserDefaults.standard.object(forKey: "editor.padding") as? Double { composition.padding = padding }
    canvas = EditorCanvas(composition: composition)

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.title = url.lastPathComponent
    window.subtitle = video == nil ? "Edit Screenshot" : "Edit Video"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    window.minSize = NSSize(width: 1080, height: 560)
    super.init(window: window)
    window.delegate = self

    scroll.contentView = CenteringClipView()
    scroll.documentView = canvas
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    scroll.allowsMagnification = true
    scroll.minMagnification = 0.05
    scroll.maxMagnification = 4
    scroll.backgroundColor = NSColor(white: 0.08, alpha: 1)
    scroll.drawsBackground = true
    NotificationCenter.default.addObserver(self, selector: #selector(userZoomed), name: NSScrollView.didEndLiveMagnifyNotification, object: scroll)

    let stageController = NSViewController()
    let stage = NSStackView(views: [scroll, timeline()])
    stage.orientation = .vertical
    stage.spacing = 0
    stage.distribution = .fill
    scroll.setContentHuggingPriority(.init(1), for: .vertical)
    stageController.view = stage
    let inspectorController = NSViewController()
    inspectorController.view = inspector
    let split = NSSplitViewController()
    let stageItem = NSSplitViewItem(viewController: stageController)
    stageItem.titlebarSeparatorStyle = .none
    inspectorItem = NSSplitViewItem(inspectorWithViewController: inspectorController)
    inspectorItem.minimumThickness = 288
    inspectorItem.maximumThickness = 288
    inspectorItem.canCollapse = true
    inspectorItem.titlebarSeparatorStyle = .none
    split.addSplitViewItem(stageItem)
    split.addSplitViewItem(inspectorItem)
    window.contentViewController = split
    window.setContentSize(NSSize(width: 1280, height: 800))

    tools.segmentCount = EditorCanvas.Tool.allCases.count
    tools.trackingMode = .selectOne
    for tool in EditorCanvas.Tool.allCases {
      tools.setImage(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.name), forSegment: tool.rawValue)
      tools.setLabel(tool.name, forSegment: tool.rawValue)
      tools.setImageScaling(.scaleProportionallyDown, forSegment: tool.rawValue)
      tools.setToolTip("\(tool.name) (\(tool.key.uppercased()))", forSegment: tool.rawValue)
    }
    tools.selectedSegment = 0
    tools.target = self
    tools.action = #selector(toolChanged)

    let toolbar = NSToolbar(identifier: "TVCapEditor")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.centeredItemIdentifiers = [.editTools]
    window.toolbar = toolbar
    window.toolbarStyle = .unified

    wireInspector(palettes: palettes)
    canvas.onWillChange = { [weak self] in self?.record() }
    canvas.onChange = { [weak self] in self?.updateSize() }
    canvas.onDiscardChange = { [weak self] in _ = self?.undoStack.popLast() }
    canvas.onSelect = { [weak self] in self?.selectionChanged() }
    syncInspector()
    toolChanged()
    window.center()
    window.makeFirstResponder(canvas)

    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, event.window === self.window else { return event }
      return self.handleKey(event) ? nil : event
    }
    startVideo()
  }

  required init?(coder: NSCoder) { fatalError() }

  // MARK: Toolbar

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    // The share picker needs its file up front, and a video export is slow.
    [.editUndo, .editRedo, .flexibleSpace, .editTools, .flexibleSpace, .inspectorTrackingSeparator, .editCopy] + (video == nil ? [.editShare] : [])
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    func button(_ label: String, _ symbol: String, _ action: Selector, tip: String) -> NSToolbarItem {
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = label
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      item.target = self
      item.action = action
      item.toolTip = tip
      item.isBordered = true
      return item
    }
    switch id {
    case .editUndo: return button("Undo", "arrow.uturn.backward", #selector(undo), tip: "Undo (⌘Z)")
    case .editRedo: return button("Redo", "arrow.uturn.forward", #selector(redo), tip: "Redo (⇧⌘Z)")
    case .editTools:
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = tools
      item.label = "Tools"
      return item
    case .editCopy: return button("Copy", "doc.on.doc", #selector(copyImage), tip: "Copy the picture (⌘C)")
    case .editShare:
      let item = NSSharingServicePickerToolbarItem(itemIdentifier: id)
      item.delegate = self
      item.label = "Share"
      item.toolTip = "Share"
      return item
    default: return nil
    }
  }

  func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
    guard let file = writeTemporary() else { return [] }
    return [file]
  }

  // MARK: Inspector

  private func wireInspector(palettes: [Palette?]) {
    inspector.onPalette = { [weak self] index in
      self?.apply { $0.palette = palettes[index] }
    }
    inspector.onColor = { [weak self] color in
      guard let self else { return }
      canvas.markColor = color
      canvas.recolorSelected(color)
      inspector.show(color: color)
    }
    for control in [inspector.style, inspector.frameStyle, inspector.shape] as [NSControl] {
      control.target = self
      control.action = #selector(styleChanged)
    }
    inspector.exportSize.target = self
    inspector.exportSize.action = #selector(exportSizeChanged)
    inspector.grain.target = self
    inspector.grain.action = #selector(styleChanged)
    inspector.padding.target = self
    inspector.padding.action = #selector(paddingChanged)
    inspector.deleteMark.target = canvas
    inspector.deleteMark.action = #selector(EditorCanvas.deleteSelectedAction)
    inspector.save.target = self
    inspector.save.action = #selector(saveImage)
    inspector.save.label = video == nil ? "Save" : "Save Video"
    inspector.saveAs.target = self
    inspector.saveAs.action = #selector(saveAsAction)
    inspector.exportSize.selectedSegment = defaults.integer(forKey: "editor.exportHalf") == 1 ? 1 : 0
  }

  private func syncInspector() {
    let c = canvas.composition
    let index = inspector.palettes.firstIndex { $0?.name == c.palette?.name } ?? 0
    inspector.show(palette: index, style: c.style)
    inspector.style.selectedSegment = c.style.rawValue
    inspector.grain.state = c.grain ? .on : .off
    inspector.padding.doubleValue = Double(c.padding)
    inspector.frameStyle.selectedSegment = c.frame.rawValue
    inspector.shape.selectedSegment = c.shape.rawValue
    for control in [inspector.style, inspector.grain, inspector.padding, inspector.shape] as [NSControl] { control.isEnabled = c.hasBackdrop }
    inspector.show(color: canvas.markColor)
    selectionChanged()
    updateSize()
  }

  private func selectionChanged() {
    inspector.deleteMark.isHidden = canvas.selected == nil
    if let selected = canvas.selected, canvas.composition.marks.indices.contains(selected) {
      inspector.show(color: canvas.composition.marks[selected].color)
    } else {
      inspector.show(color: canvas.markColor)
    }
  }

  func updateSize() {
    let size = canvas.composition.layout.size
    let scale: CGFloat = inspector.exportSize.selectedSegment == 1 ? 0.5 : 1
    inspector.sizeLabel.stringValue = "\(Int((size.width * scale).rounded())) × \(Int((size.height * scale).rounded())) px" + (video.map { " · " + formatTime($0.end - $0.start) } ?? "")
  }

  func apply(_ change: (inout Composition) -> Void) {
    record()
    var c = canvas.composition
    change(&c)
    canvas.composition = c
    defaults.set(c.palette?.name ?? "None", forKey: "editor.palette")
    defaults.set(c.style.rawValue, forKey: "editor.style")
    defaults.set(c.grain, forKey: "editor.grain")
    defaults.set(c.frame.rawValue, forKey: "editor.frame")
    defaults.set(c.shape.rawValue, forKey: "editor.shape")
    defaults.set(Double(c.padding), forKey: "editor.padding")
    syncInspector()
    if fitting { zoomToFit() }
  }

  @objc private func exportSizeChanged() {
    defaults.set(inspector.exportSize.selectedSegment, forKey: "editor.exportHalf")
    updateSize()
  }

  @objc private func styleChanged() {
    apply {
      $0.style = GradientStyle(rawValue: inspector.style.selectedSegment) ?? .mesh
      $0.grain = inspector.grain.state == .on
      $0.frame = FrameStyle(rawValue: inspector.frameStyle.selectedSegment) ?? .tv
      $0.shape = OutputShape(rawValue: inspector.shape.selectedSegment) ?? .original
    }
  }

  private var paddingRecorded = false

  @objc private func paddingChanged() {
    if !paddingRecorded { record(); paddingRecorded = true }
    canvas.composition.padding = CGFloat(inspector.padding.doubleValue)
    updateSize()
    if fitting { zoomToFit() }
    if NSApp.currentEvent?.type == .leftMouseUp || NSApp.currentEvent?.type == .keyDown {
      paddingRecorded = false
      defaults.set(inspector.padding.doubleValue, forKey: "editor.padding")
    }
  }

  // MARK: Tools and keys

  @objc private func toolChanged() {
    canvas.tool = EditorCanvas.Tool(rawValue: tools.selectedSegment) ?? .box
    inspector.toolHint.stringValue = canvas.tool.hint + " Click a mark to select it: drag to move, ⌫ to delete."
  }

  private func select(_ tool: EditorCanvas.Tool) {
    tools.selectedSegment = tool.rawValue
    toolChanged()
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
    if canvas.isEditingText { return false }
    switch (flags, key) {
    case ([.command], "s"): saveImage()
    case ([.command, .shift], "s"): saveAs()
    case ([.command], "c"): copyImage()
    case ([.command], "z"): undo()
    case ([.command, .shift], "z"): redo()
    case ([.command], "0"): zoomToFit()
    case ([.command], "="), ([.command], "+"): zoom(by: 1.25)
    case ([.command], "-"): zoom(by: 0.8)
    case ([.command], "1"): zoom(to: 1)
    case ([.command], "w"): window?.performClose(nil)
    case ([], " ") where video != nil: togglePlay()
    case ([], _):
      guard let tool = EditorCanvas.Tool.allCases.first(where: { $0.key == key }) else { return false }
      select(tool)
    default: return false
    }
    return true
  }

  // MARK: Zoom

  func zoomToFit() {
    fitting = true
    scroll.layoutSubtreeIfNeeded()
    let available = scroll.contentView.bounds.size.applying(CGAffineTransform(scaleX: scroll.magnification, y: scroll.magnification))
    let size = canvas.frame.size
    guard size.width > 0, available.width > 0 else { return }
    let scale = min((available.width - 48) / size.width, (available.height - 48) / size.height)
    scroll.magnification = max(min(scale, scroll.maxMagnification), scroll.minMagnification)
  }

  private func zoom(by factor: CGFloat) {
    fitting = false
    scroll.animator().magnification = min(max(scroll.magnification * factor, scroll.minMagnification), scroll.maxMagnification)
  }

  private func zoom(to scale: CGFloat) {
    fitting = false
    scroll.animator().magnification = scale
  }

  @objc private func userZoomed() { fitting = false }

  func windowDidResize(_ notification: Notification) { if fitting { zoomToFit() } }

  // MARK: History

  func record() {
    undoStack.append(now)
    if undoStack.count > 200 { undoStack.removeFirst() }
    redoStack.removeAll()
  }

  @objc func undo() {
    canvas.endEditing()
    guard let previous = undoStack.popLast() else { return NSSound.beep() }
    redoStack.append(now)
    restore(previous)
  }

  @objc private func redo() {
    guard let next = redoStack.popLast() else { return NSSound.beep() }
    undoStack.append(now)
    restore(next)
  }

  private func restore(_ step: Step) {
    canvas.selected = nil
    var composition = step.composition
    if let video {
      composition.setFrame(canvas.composition.source)
      if video.start != step.start || video.end != step.end {
        (video.start, video.end) = (step.start, step.end)
        (trimBar.start, trimBar.end) = (step.start, step.end)
        scrub(to: step.start)
      }
    }
    canvas.composition = composition
    syncInspector()
    if fitting { zoomToFit() }
  }

  // MARK: Output

  private var exportScale: CGFloat { inspector.exportSize.selectedSegment == 1 ? 0.5 : 1 }

  private func png() -> Data? {
    canvas.endEditing()
    guard let image = canvas.composition.render(scale: exportScale) else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  }

  private var editedName: String { url.deletingPathExtension().lastPathComponent + (video == nil ? " edited.png" : " edited.mov") }

  @objc private func copyImage() {
    guard let data = png() else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setData(data, forType: .png)
    window?.subtitle = "Copied"
  }

  @objc func saveImage() {
    if video != nil { return exportVideo(to: url.deletingLastPathComponent().appendingPathComponent(editedName)) }
    write(to: url.deletingLastPathComponent().appendingPathComponent(editedName))
  }

  @objc private func saveAsAction() { saveAs() }

  private func saveAs() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [video == nil ? .png : .quickTimeMovie]
    panel.nameFieldStringValue = editedName
    panel.directoryURL = url.deletingLastPathComponent()
    guard let window else { return }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let target = panel.url, let self else { return }
      if self.video != nil { self.exportVideo(to: target) } else { self.write(to: target) }
    }
  }

  func write(to target: URL, quietly: Bool = false) {
    guard let data = png() else { return }
    do {
      try data.write(to: target)
      window?.subtitle = "Saved as \(target.lastPathComponent)"
    } catch {
      if !quietly { NSAlert(error: error).runModal() }
    }
  }

  private func writeTemporary() -> URL? {
    guard let data = png() else { return nil }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TVCap Share", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(editedName)
    return (try? data.write(to: file)) != nil ? file : nil
  }

  func windowWillClose(_ notification: Notification) {
    canvas.endEditing()
    exportStop?.stop()
    let waiting = exportDone
    exportDone = nil
    waiting?(CancellationError())
    video?.player.pause()
    displayLink?.invalidate()
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    NotificationCenter.default.removeObserver(self)
    Self.open.removeAll { $0 === self }
  }
}

// MARK: - Video

extension EditorWindow {
  func timeline() -> NSView {
    let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
    playButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")?.withSymbolConfiguration(config)
    playButton.isBordered = false
    playButton.contentTintColor = .white
    playButton.target = self
    playButton.action = #selector(togglePlay)
    playButton.toolTip = "Play or pause (space)"
    playButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
    timeLabel.font = monoFont(12)
    timeLabel.textColor = .secondaryLabelColor
    timeLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true
    trimBar.heightAnchor.constraint(equalToConstant: 46).isActive = true
    let bar = NSStackView(views: [playButton, trimBar, timeLabel])
    bar.spacing = 14
    bar.edgeInsets = NSEdgeInsets(top: 12, left: 18, bottom: 14, right: 18)
    bar.wantsLayer = true
    bar.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
    bar.isHidden = video == nil
    return bar
  }

  func startVideo() {
    guard let video else { return }
    trimBar.duration = video.duration
    trimBar.start = 0
    trimBar.end = video.duration
    trimBar.onWillTrim = { [weak self] in self?.record() }
    trimBar.onTrim = { [weak self] start, end in
      guard let self, let video = self.video else { return }
      let moved = start != video.start ? start : end
      video.start = start
      video.end = end
      self.scrub(to: moved)
      self.updateSize()
    }
    trimBar.onScrub = { [weak self] seconds in self?.scrub(to: seconds) }
    video.thumbnails(count: 12, height: 42) { [weak self] images in self?.trimBar.thumbnails = images }
    let link = canvas.displayLink(target: self, selector: #selector(tick(_:)))
    link.add(to: .main, forMode: .common)
    link.isPaused = true
    displayLink = link
    updateSize()
  }

  @objc func tick(_ link: CADisplayLink) {
    guard let video else { return }
    let time = video.output.itemTime(forHostTime: CACurrentMediaTime())
    if let frame = video.currentFrame(at: time) { canvas.composition.setFrame(frame) }
    let seconds = time.seconds
    if seconds.isFinite {
      trimBar.playhead = min(max(seconds, video.start), video.end)
      timeLabel.stringValue = formatTime(trimBar.playhead - video.start)
    }
    if video.player.rate > 0, seconds >= video.end - 0.01 {
      video.player.seek(to: CMTime(seconds: video.start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    } else if video.player.rate == 0 {
      link.isPaused = true
      updatePlayButton()
    }
  }

  @objc func togglePlay() {
    guard let video else { return }
    if video.player.rate > 0 {
      video.player.pause()
    } else {
      let now = video.player.currentTime().seconds
      if now < video.start || now >= video.end - 0.05 {
        video.player.seek(to: CMTime(seconds: video.start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
      }
      video.player.play()
      displayLink?.isPaused = false
    }
    updatePlayButton()
  }

  private func updatePlayButton() {
    let playing = (video?.player.rate ?? 0) > 0
    let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
    playButton.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: playing ? "Pause" : "Play")?
      .withSymbolConfiguration(config)
  }

  func scrub(to seconds: Double) {
    guard let video else { return }
    video.player.pause()
    updatePlayButton()
    trimBar.playhead = seconds
    timeLabel.stringValue = formatTime(seconds - video.start)
    if seeking { pendingSeek = seconds; return }
    seeking = true
    let time = CMTime(seconds: seconds, preferredTimescale: 600)
    video.player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        if let frame = video.currentFrame(at: time) {
          self.canvas.composition.setFrame(frame)
        } else {
          // An earlier request can finish after a later one.
          video.exactFrame(at: seconds) { [weak self] image in
            if let image, let self, self.trimBar.playhead == seconds { self.canvas.composition.setFrame(image) }
          }
        }
        self.seeking = false
        if let next = self.pendingSeek {
          self.pendingSeek = nil
          self.scrub(to: next)
        }
      }
    }
  }

  func exportVideo(to target: URL) {
    guard let video, !exporting else { return }
    canvas.endEditing()
    video.player.pause()
    updatePlayButton()
    exporting = true
    let range = CMTimeRange(start: CMTime(seconds: video.start, preferredTimescale: 600), end: CMTime(seconds: video.end, preferredTimescale: 600))
    let composition = canvas.composition, scale = exportScale, asset = video.asset
    let stop = ExportStop()
    exportStop = stop
    window?.subtitle = "Exporting…"
    inspector.save.progress = 0
    inspector.save.label = "Exporting…"
    inspector.saveAs.isEnabled = false
    Task.detached { [weak self] in
      var failure: Error?
      do {
        try await VideoExport.write(asset, range: range, composition: composition, scale: scale, to: target, cancelled: { stop.isStopped }) { fraction in
          DispatchQueue.main.async {
            guard let self, self.exporting else { return }
            self.window?.subtitle = "Exporting \(Int(fraction * 100))%"
            self.inspector.save.progress = CGFloat(fraction)
            self.inspector.save.label = "Exporting \(Int(fraction * 100))%"
          }
        }
      } catch { failure = error }
      await MainActor.run { [failure, weak self] in
        guard let self else { return }
        self.exporting = false
        self.inspector.save.progress = nil
        self.inspector.save.label = "Save Video"
        self.inspector.saveAs.isEnabled = true
        let done = self.exportDone
        self.exportDone = nil
        if let failure {
          self.window?.subtitle = "Export failed"
          if done == nil { NSAlert(error: failure).runModal() }
        } else {
          self.window?.subtitle = "Saved as \(target.lastPathComponent)"
        }
        done?(failure)
      }
    }
  }
}

extension EditorCanvas {
  @objc func deleteSelectedAction() { deleteSelected() }
}

extension AppDelegate {
  func openEditor(_ url: URL) {
    if VideoClip.isVideo(url) { lastMovie = url } else { lastShot = url }
    EditorWindow.show(url) { [weak self] opened in if !opened { self?.flash("Couldn’t open \(url.lastPathComponent)") } }
  }

  @objc func editLastScreenshot() {
    func modified(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
    if let latest = [lastShot, lastMovie].compactMap({ $0 }).max(by: { modified($0) < modified($1) }) { return openEditor(latest) }
    editScreenshot()
  }

  @objc func editScreenshot() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.png, .jpeg, .movie]
    panel.directoryURL = Paths.captures
    guard panel.runModal() == .OK, let url = panel.url else { return }
    openEditor(url)
  }
}
