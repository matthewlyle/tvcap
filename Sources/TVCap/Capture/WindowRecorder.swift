import AppKit
import ScreenCaptureKit

final class WindowRecorder: NSObject, SCRecordingOutputDelegate {
  private var stream: SCStream?
  private var output: SCRecordingOutput?
  private var started: Date?
  private var url: URL?
  private var commands: [[String: Any]] = []
  private var finished: ((String) -> Void)?
  private var starting = false

  var isRecording: Bool { stream != nil }

  func start(around windows: [NSWindow], to url: URL, _ respond: @escaping (String) -> Void) {
    guard stream == nil, !starting else { return respond("error already recording a demo") }
    starting = true
    Task { @MainActor in
      defer { starting = false }
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let numbers = Set(windows.map { CGWindowID($0.windowNumber) })
        let ours = content.windows.filter { numbers.contains($0.windowID) }
        guard !ours.isEmpty, let display = content.displays.first(where: { $0.frame.intersects(ours[0].frame) }) else {
          return respond("error TVCap's window isn't on screen")
        }
        let union = ours.map(\.frame).reduce(ours[0].frame) { $0.union($1) }.insetBy(dx: -24, dy: -24)
        let crop = union.intersection(display.frame).offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        guard let app = content.applications.first(where: { $0.processID == getpid() }) else { return respond("error TVCap isn't capturable") }
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = crop
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int(crop.width * scale) & ~1
        config.height = Int(crop.height * scale) & ~1
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = false
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = url
        recordingConfig.outputFileType = .mov
        recordingConfig.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: recordingConfig, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        self.stream = stream
        self.output = output
        self.url = url
        self.commands = []
        self.started = Date()
        respond("ok \(url.path)")
      } catch {
        respond("error \(error.localizedDescription)")
      }
    }
  }

  func note(_ command: String) {
    guard let started else { return }
    commands.append(["t": (Date().timeIntervalSince(started) * 1000).rounded() / 1000, "command": command])
  }

  func stop(_ respond: @escaping (String) -> Void) {
    guard let stream else { return respond("error no demo recording") }
    guard finished == nil else { return respond("error the demo recording is already stopping") }
    finished = respond
    Task { @MainActor in
      // A stream that already ended never reports finishing.
      do { try await stream.stopCapture() } catch { finish(error) }
    }
  }

  func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    DispatchQueue.main.async { self.started = Date() }
  }

  func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    DispatchQueue.main.async { self.finish(nil) }
  }

  func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
    DispatchQueue.main.async { self.finish(error) }
  }

  private func finish(_ error: Error?) {
    guard stream != nil else { return }
    if let url {
      let log = url.deletingPathExtension().appendingPathExtension("commands.json")
      if let data = try? JSONSerialization.data(withJSONObject: commands, options: [.prettyPrinted]) { try? data.write(to: log) }
    }
    let reply = error.map { "error \($0.localizedDescription)" } ?? "ok \(url?.path ?? "")"
    stream = nil
    output = nil
    started = nil
    finished?(reply)
    finished = nil
  }
}
