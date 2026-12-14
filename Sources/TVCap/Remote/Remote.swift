import Foundation

// MARK: - Remote (pyatv, run as a child process)
final class Remote {
  private var process: Process?
  private let queue = DispatchQueue(label: "tvcap.remote")
  private let replies = DispatchQueue(label: "tvcap.remote.replies")
  private var stream: Int32 = -1
  var simulator: SimulatorRemote?

  func warm() {
    guard simulator == nil else { return }
    queue.async { [self] in if stream < 0 { reconnect() } }
  }

  func button(_ down: Bool, _ key: String) {
    if let simulator { return simulator.button(down, key) }
    queue.async { [self] in
      let line = "\(down ? "down" : "up") \(key)"
      if stream >= 0, writeAll(stream, line) { return }
      reconnect()
      if stream >= 0 { _ = writeAll(stream, line) }
    }
  }

  func send(_ command: String, _ done: @escaping (String) -> Void) {
    if let simulator {
      return simulator.queue.async {
        let result = simulator.run(command)
        DispatchQueue.main.async { done(result) }
      }
    }
    let slow = ["wake", "paired", "pair", "power"].contains(command.split(separator: " ").first.map(String.init) ?? "")
    (slow ? DispatchQueue.global(qos: .utility) : replies).async { [self] in
      var reply = ask(Launch.remoteSocketPath, command)
      if reply == nil {
        queue.sync { if connectUnix(Launch.remoteSocketPath).map({ close($0) }) == nil { start() } }
        reply = ask(Launch.remoteSocketPath, command)
      }
      let result = reply ?? "error remote not available"
      DispatchQueue.main.async { done(result) }
    }
  }

  func probe(_ command: String, _ done: @escaping (String) -> Void) {
    if simulator != nil { return send(command, done) }
    DispatchQueue.global(qos: .utility).async {
      let result = ask(Launch.remoteSocketPath, command) ?? "error remote not available"
      DispatchQueue.main.async { done(result) }
    }
  }

  private func reconnect() {
    if stream >= 0 { close(stream) }
    if let fd = connectUnix(Launch.remoteSocketPath) { stream = fd; return }
    start()
    stream = connectUnix(Launch.remoteSocketPath) ?? -1
  }

  private func start() {
    process?.terminate()
    let p = Process()
    p.executableURL = Paths.python
    // -B keeps bytecode out of the signed app.
    p.arguments = ["-I", "-B", Paths.resources.appendingPathComponent("remote.py").path, Launch.remoteSocketPath, Source.remoteTarget]
    let out = Pipe()
    p.standardOutput = out
    let logURL = Paths.data.appendingPathComponent("remote.log")
    FileManager.default.createFile(atPath: logURL.path, contents: nil)
    p.standardError = (try? FileHandle(forWritingTo: logURL)) ?? FileHandle.nullDevice
    let ready = DispatchSemaphore(value: 0)
    out.fileHandleForReading.readabilityHandler = { handle in
      if String(decoding: handle.availableData, as: UTF8.self).contains("READY") {
        handle.readabilityHandler = nil
        ready.signal()
      }
    }
    p.terminationHandler = { _ in ready.signal() }
    do { try p.run() } catch { log("remote: \(error)"); return }
    process = p
    _ = ready.wait(timeout: .now() + 15)
  }

  func stop() {
    queue.async { [self] in
      if stream >= 0 { close(stream); stream = -1 }
      _ = ask(Launch.remoteSocketPath, "quit", timeout: 2)
      process?.terminate()
      process = nil
    }
  }

  func restart() {
    stop()
    warm()
  }
}
