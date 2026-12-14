import AppKit

// MARK: - Waking the TV

extension AppDelegate {
  @objc func wakeTV() {
    connecting.showWaking()
    remote.send("wake") { [weak self] reply in
      DispatchQueue.main.async {
        guard let self else { return }
        guard reply.hasPrefix("ok") else { return self.connecting.wakeFailed(reply.replacingOccurrences(of: "error ", with: "")) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
          guard let self, self.tvAsleep || self.capture?.hasFrame == false else { return }
          self.connecting.wakeFailed("the TV is on but isn't sending a picture yet")
        }
      }
    }
  }
}

// MARK: - Noticing the TV fall asleep

extension AppDelegate {
  func watchForSleep(_ capture: Capture, fps: Int) {
    guard capture.hasFrame, capture.simulator == nil else { return }
    if fps > 0 {
      stillSince = nil
      if tvAsleep { tvAsleep = false }
      return
    }
    let now = Date()
    if stillSince == nil { stillSince = now }
    guard !tvAsleep, now.timeIntervalSince(stillSince!) > 3, now.timeIntervalSince(lastPowerCheck) > 15 else { return }
    lastPowerCheck = now
    remote.probe("power") { [weak self] reply in
      DispatchQueue.main.async {
        guard let self, reply == "ok off", self.stillSince != nil, !self.tvAsleep else { return }
        self.tvAsleep = true
        self.connecting.showWaiting(for: capture.name, overPicture: true)
        self.connecting.alphaValue = 1
        self.connecting.isHidden = false
        self.refresh()
      }
    }
  }
}
