import AppKit
import AVFoundation

// MARK: - Presses, screenshots and recordings

extension AppDelegate {
  func press(_ keys: String, _ respond: @escaping (String) -> Void = { _ in }) {
    lastActivity = Date()
    for (i, token) in keys.split(separator: " ").enumerated() {
      guard let name = token.split(separator: ":").first else { continue }
      let key = String(name), at = Double(i) * 0.2
      DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in self?.sidebar?.remote.light(key, true) }
      DispatchQueue.main.asyncAfter(deadline: .now() + at + 0.16) { [weak self] in self?.sidebar?.remote.light(key, false) }
    }
    remote.send("press \(keys)") { [weak self] reply in
      self?.capture?.noteKeys(reply)
      if !reply.hasPrefix("ok") { self?.flash(reply) }
      respond(reply)
    }
  }

  func button(_ down: Bool, _ key: String) {
    lastActivity = Date()
    remote.button(down, key)
    macros.note(down ? "down" : "up", key)
    sidebar?.remote.light(key, down)
    if down { capture?.noteKeys("ok \(key)=\(Date().timeIntervalSince1970)") }
    showEcho(key, held: down)
  }

  func shot(to url: URL, width: CGFloat?, copy: Bool, _ respond: @escaping (String) -> Void) {
    guard let capture else { return respond("error not connected") }
    capture.frame(after: Date().timeIntervalSince1970, timeout: 0.3) { buffer, at in
      guard let buffer else { return respond("error no picture from \(Source.deviceName) yet: is the TV asleep? Try: tvcap wake") }
      DispatchQueue.global(qos: .userInitiated).async {
        let image = capture.image(buffer, width: width)
        do {
          try capture.savePNG(image, to: url)
          if copy, let cg = capture.ciContext.createCGImage(image, from: image.extent) {
            DispatchQueue.main.async {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.writeObjects([NSImage(cgImage: cg, size: .zero)])
            }
          }
          respond("ok \(url.path) \(String(format: "%.3f", at))")
        } catch { respond("error \(error.localizedDescription)") }
      }
    }
  }

  func captureURL(_ ext: String, name: String = "TVCap") -> URL {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
    return Paths.captures.appendingPathComponent("\(name) \(formatter.string(from: Date())).\(ext)")
  }

  @objc func takeScreenshot() {
    let url = captureURL("png")
    shutter()
    shot(to: url, width: nil, copy: true) { [weak self] reply in
      DispatchQueue.main.async {
        guard reply.hasPrefix("ok") else { self?.flash(reply); return }
        self?.lastShot = url
        self?.flash("Screenshot saved and copied", action: "Edit…") { self?.openEditor(url) }
      }
    }
  }

  @objc func toggleRecording() {
    guard let capture else { return }
    if let url = capture.recordingURL {
      capture.stopRecording { [weak self] reply in
        guard reply.hasPrefix("ok") else { self?.flash(reply); return }
        self?.lastMovie = url
        self?.flashSavedVideo("Recording saved", url)
      }
    } else {
      capture.startRecording(to: captureURL("mov")) { [weak self] reply in if !reply.hasPrefix("ok") { self?.flash(reply) } }
    }
  }

  @objc func openCaptures() {
    try? FileManager.default.createDirectory(at: Paths.captures, withIntermediateDirectories: true)
    NSWorkspace.shared.open(Paths.captures)
  }

  @objc func toggleSmoothMotion() { setSmoothMotion(!(preview?.video.smoothsMotion ?? false)) }

  func setSmoothMotion(_ on: Bool) {
    preview?.video.smoothsMotion = on
    Prefs.smoothsMotion = on
    flash(on ? "Smooth motion: frames play evenly, a little behind the TV" : "Lowest delay: each frame shows as it arrives")
  }

  @objc func toggleHelp() {
    guard let help else { return }
    animate(help, show: help.alphaValue < 0.5)
  }

  @objc func showWindow() {
    guard let capture else { window?.makeKeyAndOrderFront(nil); return }
    if window == nil { buildWindow(capture) }
    remote.warm()
    checkPairing()
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    preview?.video.isIdle = playback != nil
    window?.makeKeyAndOrderFront(nil)
    refresh()
  }

  @objc func quit() {
    remote.stop()
    let recording = capture?.recordingURL != nil
    var waiting = (demo.isRecording ? 1 : 0) + (recording ? 1 : 0)
    guard waiting > 0 else { return finish() }
    let one: (String) -> Void = { [weak self] _ in
      waiting -= 1
      if waiting == 0 { self?.finish() }
    }
    if demo.isRecording { demo.stop(one) }
    if recording { capture?.stopRecording(one) }
  }

  func finish() {
    capture?.stop()
    unlink(Launch.socketPath)
    exit(0)
  }
}
