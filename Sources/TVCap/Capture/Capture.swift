import AppKit
import SimBridge
import AVFoundation
import SimBridge
import CoreImage
import CoreMediaIO
import Darwin

// MARK: - Capture

final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
  let device: AVCaptureDevice?
  let simulator: SimBridge?
  let name: String
  private let simulatorFrames = SimulatorFrames()
  let session = AVCaptureSession()
  let frames = AVCaptureVideoDataOutput()
  let audio = AVCaptureAudioDataOutput()
  let queue = DispatchQueue(label: "tvcap.frames")
  let ciContext = CIContext()

  private var latest: CVPixelBuffer?
  private var latestAt: TimeInterval = 0
  private var latestPTS = CMTime.zero
  private var frameTimes: [TimeInterval] = []
  private var waiters: [(after: TimeInterval, call: (CVPixelBuffer?, TimeInterval) -> Void)] = []
  private var audioFormat: CMAudioFormatDescription?
  private var writer: AVAssetWriter?
  private var videoInput: AVAssetWriterInput?
  private var audioInput: AVAssetWriterInput?
  private var firstPTS: CMTime?
  private var lastPTS: CMTime?
  private var startReply: ((String) -> Void)?
  private var stillTimer: DispatchSourceTimer?

  // Main thread only.
  private(set) var recordingURL: URL?
  private(set) var recordingStarted: Date?
  private var stopping = false
  private var events: [[String: Any]] = []
  var onRecordingChange: (() -> Void)?

  init(device: AVCaptureDevice) throws {
    self.device = device
    simulator = nil
    name = device.localizedName
    super.init()
    let input = try AVCaptureDeviceInput(device: device)
    guard session.canAddInput(input) else { throw NSError(domain: "tvcap", code: 4) }
    session.addInput(input)
    frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    frames.alwaysDiscardsLateVideoFrames = true
    frames.setSampleBufferDelegate(self, queue: queue)
    audio.setSampleBufferDelegate(self, queue: queue)
    guard session.canAddOutput(frames) else { throw NSError(domain: "tvcap", code: 5) }
    session.addOutput(frames)
    if session.canAddOutput(audio) { session.addOutput(audio) }
    session.startRunning()
  }

  func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    if output === frames { statsLock.withLock { droppedFrames += 1 } }
  }

  init(simulator udid: String) throws {
    guard let bridge = SimBridge(udid: udid), bridge.isBooted else {
      throw NSError(domain: "tvcap", code: 6, userInfo: [NSLocalizedDescriptionKey: "that simulator isn't running"])
    }
    device = nil
    simulator = bridge
    name = bridge.name
    super.init()
    let frames = simulatorFrames
    let started = bridge.startFrames { [weak self] surface in
      guard let sample = frames.sample(from: surface), let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
      self?.queue.async { self?.ingest(sample, buffer) }
    }
    guard started else {
      throw NSError(domain: "tvcap", code: 7, userInfo: [NSLocalizedDescriptionKey: "couldn't read the simulator's screen with this Xcode"])
    }
  }

  func stop() {
    session.stopRunning()
    simulator?.stopFrames()
    frameSink = nil
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    if output === audio { return appendAudio(sampleBuffer) }
    guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    ingest(sampleBuffer, buffer)
  }

  private func ingest(_ sampleBuffer: CMSampleBuffer, _ buffer: CVPixelBuffer) {
    let now = Date().timeIntervalSince1970
    statsLock.withLock {
      frameArrivals.append((CACurrentMediaTime(), sampleBuffer.presentationTimeStamp.seconds))
      if frameArrivals.count > 1200 { frameArrivals.removeFirst(600) }
    }
    latest = buffer
    latestAt = now
    latestPTS = sampleBuffer.presentationTimeStamp
    frameTimes.append(now)
    frameTimes.removeAll { now - $0 > 1 }
    statsLock.withLock { statFrameTimes = frameTimes; statHasFrame = true; statHeight = CVPixelBufferGetHeight(buffer) }
    frameSink?(buffer, sampleBuffer.presentationTimeStamp.seconds)
    let ready = waiters.filter { $0.after <= now }
    waiters.removeAll { $0.after <= now }
    ready.forEach { $0.call(buffer, now) }
    appendVideo(sampleBuffer, buffer, arrivedAt: now)
  }

  func frame(after: TimeInterval, timeout: TimeInterval, _ done: @escaping (CVPixelBuffer?, TimeInterval) -> Void) {
    queue.async { [self] in
      var called = false
      let once: (CVPixelBuffer?, TimeInterval) -> Void = { b, t in
        if !called { called = true; done(b, t) }
      }
      if latestAt > after, let latest { return once(latest, latestAt) }
      waiters.append((after, once))
      queue.asyncAfter(deadline: .now() + timeout) { [self] in once(latest, latestAt) }
    }
  }

  private let statsLock = NSLock()
  private var statFrameTimes: [TimeInterval] = []
  private var statHasFrame = false
  private var statHeight = 0
  private var droppedFrames = 0
  private var frameArrivals: [(at: Double, pts: Double)] = []
  func smoothness(reset: Bool) -> (dropped: Int, arrivalGaps: [Double], sentGaps: [Double]) {
    statsLock.withLock {
      let arrived = zip(frameArrivals.dropFirst(), frameArrivals).map { ($0.at - $1.at) * 1000 }
      let sent = zip(frameArrivals.dropFirst(), frameArrivals).map { ($0.pts - $1.pts) * 1000 }
      let result = (droppedFrames, arrived, sent)
      if reset { droppedFrames = 0; frameArrivals = [] }
      return result
    }
  }
  private var sink: ((CVPixelBuffer, Double) -> Void)?
  /// Called on `queue`.
  var frameSink: ((CVPixelBuffer, Double) -> Void)? {
    get { statsLock.withLock { sink } }
    set { statsLock.withLock { sink = newValue } }
  }
  var recentFPS: Int {
    let now = Date().timeIntervalSince1970
    return statsLock.withLock { statFrameTimes.filter { now - $0 <= 1 }.count }
  }
  var hasFrame: Bool { statsLock.withLock { statHasFrame } }
  var frameHeight: Int { statsLock.withLock { statHeight } }

  func image(_ buffer: CVPixelBuffer, width: CGFloat?) -> CIImage {
    var image = CIImage(cvPixelBuffer: buffer)
    if let width, width < image.extent.width {
      image = image.applyingFilter("CILanczosScaleTransform", parameters: [
        kCIInputScaleKey: width / image.extent.width, kCIInputAspectRatioKey: 1,
      ])
    }
    return image
  }

  func savePNG(_ image: CIImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try ciContext.writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
  }

  // MARK: Recording

  func startRecording(to url: URL, _ done: @escaping (String) -> Void) {
    if let recordingURL { return done("error already recording \(recordingURL.path)") }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: url)
    let newWriter: AVAssetWriter
    do { newWriter = try AVAssetWriter(outputURL: url, fileType: .mov) } catch { return done("error \(error.localizedDescription)") }
    recordingURL = url
    recordingStarted = Date()
    events = []
    onRecordingChange?()
    queue.async { [self] in
      writer = newWriter
      firstPTS = nil
      arrivals = []
      lastPTS = nil
      startReply = { reply in DispatchQueue.main.async { done(reply) } }
      let timer = DispatchSource.makeTimerSource(queue: queue)
      timer.schedule(deadline: .now(), repeating: 1.0 / 30)
      timer.setEventHandler { [weak self] in self?.appendStill(heldBack: 0.25) }
      timer.resume()
      stillTimer = timer
      queue.asyncAfter(deadline: .now() + 4) { [weak self] in
        guard let self, writer === newWriter, firstPTS == nil else { return }
        failWriting(NoPicture())
      }
    }
  }

  private struct NoPicture: LocalizedError {
    var errorDescription: String? { "no picture is arriving: is the TV asleep? Try: tvcap wake" }
  }

  private func appendStill(heldBack: Double) {
    guard writer != nil, let latest else { return }
    let idle = Date().timeIntervalSince1970 - latestAt
    guard idle > heldBack + 0.05 else { return }
    let pts = latestPTS + CMTime(seconds: idle - heldBack, preferredTimescale: 600)
    if let lastPTS, pts < lastPTS + CMTime(value: 1, timescale: 60) { return }
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: latest, formatDescriptionOut: &format)
    guard let format else { return }
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: latest, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample)
    if let sample { appendVideo(sample, latest, arrivedAt: nil) }
  }

  private func appendVideo(_ sample: CMSampleBuffer, _ buffer: CVPixelBuffer, arrivedAt: TimeInterval?) {
    guard let writer else { return }
    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
    if writer.status == .unknown {
      let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: CVPixelBufferGetWidth(buffer),
        AVVideoHeightKey: CVPixelBufferGetHeight(buffer),
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000],
      ])
      video.expectsMediaDataInRealTime = true
      writer.add(video)
      videoInput = video
      if let audioFormat, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(audioFormat)?.pointee {
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC,
          AVSampleRateKey: asbd.mSampleRate,
          AVNumberOfChannelsKey: min(Int(asbd.mChannelsPerFrame), 2),
          AVEncoderBitRateKey: 192_000,
        ], sourceFormatHint: audioFormat)
        sound.expectsMediaDataInRealTime = true
        if writer.canAdd(sound) { writer.add(sound); audioInput = sound }
      }
      guard writer.startWriting() else { return failWriting(writer.error) }
      writer.startSession(atSourceTime: pts)
      firstPTS = pts
    }
    if writer.status == .failed { return failWriting(writer.error) }
    if let lastPTS, pts <= lastPTS { return }
    guard writer.status == .writing, let videoInput, let firstPTS, videoInput.isReadyForMoreMediaData else { return }
    guard videoInput.append(sample) else { return }
    lastPTS = pts
    if let arrivedAt { arrivals.append((at: arrivedAt, pts: (pts - firstPTS).seconds)) }
    startReply?("ok \(writer.outputURL.path) \(String(format: "%.3f", arrivedAt ?? Date().timeIntervalSince1970))")
    startReply = nil
  }

  private func appendAudio(_ sample: CMSampleBuffer) {
    audioFormat = CMSampleBufferGetFormatDescription(sample)
    guard let writer, writer.status == .writing, let firstPTS, let audioInput, audioInput.isReadyForMoreMediaData,
      CMSampleBufferGetPresentationTimeStamp(sample) >= firstPTS else { return }
    audioInput.append(sample)
  }

  private var arrivals: [(at: TimeInterval, pts: Double)] = []

  private func endWriting() -> ((String) -> Void)? {
    stillTimer?.cancel()
    stillTimer = nil
    writer = nil
    videoInput = nil
    audioInput = nil
    defer { startReply = nil }
    return startReply
  }

  private func failWriting(_ error: Error?) {
    let reason = error?.localizedDescription ?? "writing failed"
    log("recording failed: \(reason)")
    writer?.cancelWriting()
    let pending = endWriting()
    pending?("error \(reason)")
    DispatchQueue.main.async { [self] in
      guard recordingURL != nil, !stopping else { return }
      recordingURL = nil
      recordingStarted = nil
      onRecordingChange?()
    }
  }

  func stopRecording(_ done: @escaping (String) -> Void) {
    guard let url = recordingURL else { return done("error not recording") }
    guard !stopping else { return done("error already stopping") }
    stopping = true
    queue.async { [self] in
      appendStill(heldBack: 0)
      guard let writer, writer.status == .writing, let firstPTS, let lastPTS else {
        let reason = self.writer?.error?.localizedDescription ?? "no frames recorded"
        self.writer?.cancelWriting()
        let pending = endWriting()
        pending?("error \(reason)")
        return DispatchQueue.main.async { [self] in finishRecording("error \(reason)", done) }
      }
      videoInput?.markAsFinished()
      audioInput?.markAsFinished()
      _ = endWriting()
      writer.endSession(atSourceTime: lastPTS)
      let seconds = (lastPTS - firstPTS).seconds
      // The stream's timestamps don't share a clock with the Mac.
      let offsets = arrivals.map { $0.at - $0.pts }.sorted()
      let arrivalOffset = offsets.isEmpty ? nil : offsets[offsets.count / 2]
      writer.finishWriting { [self] in
        DispatchQueue.main.async { [self] in
          guard writer.status == .completed else {
            return finishRecording("error \(writer.error?.localizedDescription ?? "writing failed")", done)
          }
          writeEvents(for: url, arrivalOffset: arrivalOffset)
          finishRecording("ok \(url.path) \(String(format: "%.2f", seconds))", done)
        }
      }
    }
  }

  private func finishRecording(_ reply: String, _ done: (String) -> Void) {
    recordingURL = nil
    recordingStarted = nil
    stopping = false
    onRecordingChange?()
    done(reply)
  }

  func noteKeys(_ reply: String) {
    guard recordingURL != nil, reply.hasPrefix("ok ") else { return }
    for pair in reply.dropFirst(3).split(separator: " ") {
      let parts = pair.split(separator: "=")
      guard parts.count == 2, let sent = Double(parts[1]) else { continue }
      events.append(["key": String(parts[0]), "epoch": sent])
    }
  }

  private func writeEvents(for movieURL: URL, arrivalOffset: TimeInterval?) {
    guard let arrivalOffset else { return }
    let presses = events.map { e -> [String: Any] in
      ["key": e["key"]!, "t": Int((((e["epoch"] as! Double) - arrivalOffset) * 1000).rounded())]
    }
    let json: [String: Any] = ["device": name, "presses": presses]
    let url = movieURL.deletingPathExtension().appendingPathExtension("events.json")
    if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
      try? data.write(to: url)
    }
  }
}
