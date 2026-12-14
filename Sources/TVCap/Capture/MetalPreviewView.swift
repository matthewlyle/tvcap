import AppKit
import CoreVideo
import Metal
import MetalPerformanceShaders
import QuartzCore

final class MetalPreviewView: NSView {
  private let device = MTLCreateSystemDefaultDevice()!
  private lazy var queue = device.makeCommandQueue()!
  private var textureCache: CVMetalTextureCache?
  private let renderQueue = DispatchQueue(label: "tvcap.render", qos: .userInteractive)
  private let lock = NSLock()
  private var pending: (CVPixelBuffer, CFTimeInterval)?
  private var rendering = false
  private var displayLatencies: [(at: CFTimeInterval, ms: Double)] = []
  private var skippedFrames = 0
  private var unpresentedFrames = 0
  private var presentTimes: [CFTimeInterval] = []
  private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func makeBackingLayer() -> CALayer {
    let layer = CAMetalLayer()
    layer.device = device
    layer.pixelFormat = .bgra8Unorm
    layer.framebufferOnly = false
    layer.maximumDrawableCount = 2
    layer.isOpaque = true
    layer.backgroundColor = NSColor.black.cgColor
    layer.allowsNextDrawableTimeout = true
    layer.displaySyncEnabled = false
    return layer
  }

  private var refreshLink: CADisplayLink?
  private var pacingThread: Thread?
  private var queued: [(buffer: CVPixelBuffer, pts: Double, arrived: CFTimeInterval)] = []
  private var pacer = FramePacer()
  private var smooth = false

  var smoothsMotion: Bool {
    get { lock.withLock { smooth } }
    set {
      lock.withLock { smooth = newValue; queued.removeAll(); pacer = FramePacer() }
      metalLayer.displaySyncEnabled = newValue
    }
  }

  var smoothHold: Double? { lock.withLock { smooth ? pacer.hold * 1000 : nil } }

  func paceTick(_ link: CADisplayLink) {
    let frame: (CVPixelBuffer, CFTimeInterval)? = lock.withLock {
      guard smooth else { return nil }
      let due = pacer.due(at: link.targetTimestamp)
      guard let i = queued.lastIndex(where: { $0.pts <= due }) else { return nil }
      skippedFrames += i
      let frame = queued[i]
      queued.removeFirst(i + 1)
      return (frame.buffer, frame.arrived)
    }
    if let frame { draw(frame.0, arrived: frame.1) }
  }

  // ProMotion drops to 60 Hz or less for video-like content. A display link asking for
  // 120 Hz keeps the screen at 120.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refreshLink?.invalidate()
    refreshLink = nil
    pacingThread?.cancel()
    pacingThread = nil
    guard window != nil else { return }
    let link = displayLink(target: self, selector: #selector(refreshTick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
    link.add(to: .main, forMode: .common)
    refreshLink = link
    pacingThread = startPacing()
  }

  @objc private func refreshTick(_ link: CADisplayLink) {}

  override func layout() {
    super.layout()
    let scale = window?.backingScaleFactor ?? 2
    metalLayer.contentsScale = scale
    metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
  }

  var displayLatency: (median: Double, max: Double)? {
    lock.withLock {
      let now = CACurrentMediaTime()
      let sorted = displayLatencies.filter { now - $0.at < 2 }.map(\.ms).sorted()
      guard !sorted.isEmpty else { return nil }
      return (sorted[sorted.count / 2], sorted.last!)
    }
  }

  func smoothness(reset: Bool) -> (skipped: Int, unpresented: Int, gaps: [Double]) {
    lock.withLock {
      let gaps = zip(presentTimes.dropFirst(), presentTimes).map { ($0 - $1) * 1000 }
      let result = (skippedFrames, unpresentedFrames, gaps)
      if reset { skippedFrames = 0; unpresentedFrames = 0; presentTimes = [] }
      return result
    }
  }

  private var idle = false
  var isIdle: Bool {
    get { lock.withLock { idle } }
    set { lock.withLock { idle = newValue; if newValue { queued.removeAll() } } }
  }

  func show(_ buffer: CVPixelBuffer, pts: Double) {
    if lock.withLock({ idle }) { return }
    let arrived = CACurrentMediaTime()
    let queuedForPacing: Bool = lock.withLock {
      guard smooth else { return false }
      pacer.note(arrived: arrived, pts: pts)
      queued.append((buffer, pts, arrived))
      if queued.count > 40 { queued.removeFirst(); skippedFrames += 1 }
      return true
    }
    if queuedForPacing { return }
    let start: Bool = lock.withLock {
      if pending != nil { skippedFrames += 1 }
      pending = (buffer, arrived)
      if rendering { return false }
      rendering = true
      return true
    }
    if start { renderQueue.async { [self] in drain() } }
  }

  private func drain() {
    while let (buffer, arrived) = lock.withLock({ () -> (CVPixelBuffer, CFTimeInterval)? in
      defer { pending = nil }
      if pending == nil { rendering = false }
      return pending
    }) {
      draw(buffer, arrived: arrived)
    }
  }

  fileprivate func draw(_ buffer: CVPixelBuffer, arrived: CFTimeInterval) {
    guard let textureCache else { return }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    var cvTexture: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
    guard let cvTexture, let source = CVMetalTextureGetTexture(cvTexture),
      let drawable = metalLayer.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
    let target = drawable.texture

    let clear = MTLRenderPassDescriptor()
    clear.colorAttachments[0].texture = target
    clear.colorAttachments[0].loadAction = .clear
    clear.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    clear.colorAttachments[0].storeAction = .store
    commands.makeRenderCommandEncoder(descriptor: clear)?.endEncoding()

    let fitX = Double(target.width) / Double(width), fitY = Double(target.height) / Double(height)
    let scale = abs(fitX / fitY - 1) < 0.02 ? max(fitX, fitY) : min(fitX, fitY)
    let fitted = (w: Double(width) * scale, h: Double(height) * scale)
    let x = (Double(target.width) - fitted.w) / 2, y = (Double(target.height) - fitted.h) / 2
    let scaler = MPSImageBilinearScale(device: device)
    var transform = MPSScaleTransform(scaleX: scale, scaleY: scale, translateX: x, translateY: y)
    withUnsafePointer(to: &transform) { scaler.scaleTransform = $0
      let cx = max(Int(x.rounded()), 0), cy = max(Int(y.rounded()), 0)
      scaler.clipRect = MTLRegionMake2D(cx, cy, min(Int(fitted.w.rounded()), target.width - cx), min(Int(fitted.h.rounded()), target.height - cy))
      scaler.encode(commandBuffer: commands, sourceTexture: source, destinationTexture: target)
    }

    drawable.addPresentedHandler { [weak self] presented in
      guard let self else { return }
      guard presented.presentedTime > 0 else { lock.withLock { self.unpresentedFrames += 1 }; return }
      let ms = (presented.presentedTime - arrived) * 1000
      lock.withLock {
        self.displayLatencies.append((presented.presentedTime, ms))
        self.presentTimes.append(presented.presentedTime)
        if self.presentTimes.count > 1200 { self.presentTimes.removeFirst(600) }
        if self.displayLatencies.count > 120 { self.displayLatencies.removeFirst(self.displayLatencies.count - 120) }
      }
    }
    commands.present(drawable)
    commands.addCompletedHandler { _ in _ = cvTexture }  // Keeps the texture alive until the GPU is done.
    commands.commit()
  }
}

/// CADisplayLink retains its target.
private final class WeakTick: NSObject {
  weak var view: MetalPreviewView?
  init(_ view: MetalPreviewView) { self.view = view }
  @objc func tick(_ link: CADisplayLink) { view?.paceTick(link) }
}

extension MetalPreviewView {
  func startPacing() -> Thread {
    let link = displayLink(target: WeakTick(self), selector: #selector(WeakTick.tick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
    let thread = Thread {
      link.add(to: .current, forMode: .common)
      while !Thread.current.isCancelled { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25)) }
      link.invalidate()
    }
    thread.name = "tvcap.pacing"
    thread.qualityOfService = .userInteractive
    thread.start()
    return thread
  }
}
