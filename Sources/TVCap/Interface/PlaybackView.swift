import AVKit
import AppKit

final class PlaybackView: NSView {
  static let speeds: [(label: String, rate: Float)] = [("1×", 1), ("½×", 0.5), ("¼×", 0.25), ("⅛×", 0.125), ("1⁄16×", 0.0625)]

  let url: URL
  private let player: AVPlayer
  private let playerView = AVPlayerView()
  private let speed = NSSegmentedControl(labels: speeds.map(\.label), trackingMode: .selectOne, target: nil, action: nil)
  private let info = NSTextField(labelWithString: "Reading frames…")
  private var frameTimes: [Double] = []
  private var observer: Any?
  private let onLive: () -> Void
  private let onEdit: () -> Void

  init(url: URL, onLive: @escaping () -> Void, onEdit: @escaping () -> Void) {
    self.url = url
    self.onLive = onLive
    self.onEdit = onEdit
    let item = AVPlayerItem(url: url)
    item.audioTimePitchAlgorithm = .varispeed
    player = AVPlayer(playerItem: item)
    player.isMuted = true
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor

    playerView.player = player
    playerView.controlsStyle = .inline
    playerView.showsFrameSteppingButtons = true
    speed.selectedSegment = 2
    speed.target = self
    speed.action = #selector(speedChanged)
    speed.controlSize = .small
    info.font = monoFont(11)
    info.textColor = .secondaryLabelColor

    let live = NSButton(title: "Back to Live", image: NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: nil)!, target: self, action: #selector(goLive))
    live.imagePosition = .imageLeading
    live.bezelStyle = .push
    live.controlSize = .small
    live.keyEquivalent = "\u{1b}"
    let edit = NSButton(title: "Edit…", image: NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)!, target: self, action: #selector(editClip))
    edit.imagePosition = .imageLeading
    edit.bezelStyle = .push
    edit.controlSize = .small
    edit.toolTip = "Trim it and add a background, frame and marks"
    let name = textLabel(url.deletingPathExtension().lastPathComponent, size: 11, color: .tertiaryLabelColor)
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let bar = NSStackView(views: [live, speed, info, NSView(), name, edit])
    bar.spacing = 14
    bar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 14)
    bar.wantsLayer = true
    bar.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1).cgColor

    playerView.translatesAutoresizingMaskIntoConstraints = false
    bar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(playerView)
    addSubview(bar)
    NSLayoutConstraint.activate([
      playerView.leadingAnchor.constraint(equalTo: leadingAnchor), playerView.trailingAnchor.constraint(equalTo: trailingAnchor),
      playerView.topAnchor.constraint(equalTo: topAnchor), playerView.bottomAnchor.constraint(equalTo: bar.topAnchor),
      bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
      bar.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 120), queue: .main) { [weak self] _ in self?.updateInfo() }
    readFrameTimes(url)
  }

  @objc private func editClip() {
    player.pause()
    onEdit()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var acceptsFirstResponder: Bool { true }

  override func keyDown(with event: NSEvent) {
    switch (event.keyCode, event.charactersIgnoringModifiers) {
    case (49, _): togglePlay()
    case (123, _), (_, ","): step(-1)
    case (124, _), (_, "."): step(1)
    case (53, _): goLive()
    case (_, let c?) where Int(c).map({ (1...Self.speeds.count).contains($0) }) == true:
      speed.selectedSegment = Int(c)! - 1
      speedChanged()
    default: super.keyDown(with: event)
    }
  }

  private var rate: Float { Self.speeds[max(speed.selectedSegment, 0)].rate }

  func play() { player.rate = rate }

  private func togglePlay() {
    if player.rate != 0 { return player.pause() }
    if let item = player.currentItem, item.currentTime() >= item.duration { player.seek(to: .zero) }
    player.rate = rate
  }

  @objc private func speedChanged() { if player.rate != 0 { player.rate = rate } }
  @objc private func goLive() { onLive() }

  private func step(_ count: Int) {
    player.pause()
    player.currentItem?.step(byCount: count)
  }

  private func readFrameTimes(_ url: URL) {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let asset = AVURLAsset(url: url)
      guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { return }
      let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
      reader.add(output)
      reader.startReading()
      var times: [Double] = []
      while let sample = output.copyNextSampleBuffer() {
        if CMSampleBufferGetNumSamples(sample) > 0 { times.append(sample.presentationTimeStamp.seconds) }
      }
      times.sort()
      let start = times.first ?? 0
      DispatchQueue.main.async {
        self?.frameTimes = times.map { $0 - start }
        self?.updateInfo()
      }
    }
  }

  private func updateInfo() {
    guard !frameTimes.isEmpty else { return }
    let now = player.currentTime().seconds + 0.0005
    var low = 0, high = frameTimes.count - 1
    while low < high {
      let mid = (low + high + 1) / 2
      if frameTimes[mid] <= now { low = mid } else { high = mid - 1 }
    }
    let shown = String(format: "frame %d of %d · %.3f s", low + 1, frameTimes.count, frameTimes[low])
    let held = low + 1 < frameTimes.count ? String(format: " · on screen %.1f ms", (frameTimes[low + 1] - frameTimes[low]) * 1000) : ""
    info.stringValue = shown + held
  }

  func stop() {
    player.pause()
    if let observer { player.removeTimeObserver(observer) }
    observer = nil
  }
}
