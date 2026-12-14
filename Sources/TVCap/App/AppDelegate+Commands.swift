import AppKit
import AVFoundation

// MARK: - Command line tool

extension AppDelegate {
  @objc func installCommandLineTool() {
    let source = Paths.resources.appendingPathComponent("tvcap").path
    let folder = "/usr/local/bin", target = folder + "/tvcap"
    let files = FileManager.default
    var installed = false
    do {
      try files.createDirectory(atPath: folder, withIntermediateDirectories: true)
      if (try? files.destinationOfSymbolicLink(atPath: target)) != nil { try files.removeItem(atPath: target) }
      try files.createSymbolicLink(atPath: target, withDestinationPath: source)
      installed = true
    } catch {
      let quoted = "'" + source.replacingOccurrences(of: "'", with: "'\\''") + "'"
      let command = "mkdir -p \(folder) && ln -sf \(quoted) \(target)"
      let script = "do shell script \"\(command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
      var failure: NSDictionary?
      NSAppleScript(source: script)?.executeAndReturnError(&failure)
      installed = failure == nil
    }
    let alert = NSAlert()
    alert.messageText = installed ? "The tvcap command is installed" : "The tvcap command wasn’t installed"
    alert.informativeText = installed
      ? "Try it in Terminal:\n\ntvcap shot ~/Desktop/tv.png\n\nIt points into this copy of TVCap, so install it again if you move the app."
      : "You can link it yourself:\n\nsudo ln -sf \"\(source)\" \(target)"
    alert.runModal()
  }
}

// MARK: - Commands from the `tvcap` script

extension AppDelegate {
  // MARK: Socket server

  func serve() {
    unlink(Launch.socketPath)
    guard var addr = unixAddress(Launch.socketPath) else { return fail("socket path too long") }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    // The socket file takes its permissions from the umask.
    let oldMask = umask(0o077)
    let bound = withSockaddr(&addr) { Darwin.bind(fd, $0, $1) }
    umask(oldMask)
    guard bound == 0, Darwin.listen(fd, 8) == 0 else { return fail("cannot listen on \(Launch.socketPath): \(String(cString: strerror(errno)))") }
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    source.setEventHandler { [weak self] in
      let client = accept(fd, nil, nil)
      guard client >= 0 else { return }
      DispatchQueue.global().async {
        setTimeout(client, seconds: 5)
        let command = readLine(client)
        DispatchQueue.main.async {
          self?.handle(command) { text in
            _ = writeAll(client, text)
            close(client)
          }
        }
      }
    }
    source.resume()
    serverSource = source
    log("READY \(capture?.name ?? Source.deviceName) \(Launch.socketPath)")
  }

  func handle(_ command: String, _ respond: @escaping (String) -> Void) {
    lastActivity = Date()
    guard let capture else { return respond("error not connected yet: the source is still opening") }
    let words = command.split(separator: " ").map(String.init)
    if demo.isRecording, !["status", "demo"].contains(words.first ?? "") { demo.note(command) }
    guard !words.isEmpty else { return respond("ok") }
    guard let (found, used) = Command.find(words), let run = found.run else { return respond("error unknown command: \(command)") }
    let arguments = Array(words.dropFirst(used))
    guard arguments.count >= found.minimum else { return respond("error usage: tvcap \(found.name) \(found.usage)") }
    let text = String(command.dropFirst(found.name.count)).trimmingCharacters(in: .whitespaces)
    run(Command.Call(app: self, capture: capture, words: arguments, text: text, respond: respond))
  }
}
