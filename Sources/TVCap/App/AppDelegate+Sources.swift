import AppKit
import SimBridge

// MARK: - Sources: an Apple TV or a tvOS simulator

extension AppDelegate {
  func simulatorIsRunning(_ simulator: SimBridge) -> Bool {
    let now = Date()
    if now.timeIntervalSince(lastSimulatorCheck) > 2 {
      lastSimulatorCheck = now
      simulatorWasRunning = simulator.isBooted
    }
    return simulatorWasRunning
  }

  func fillSourceMenu(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ value: String, on: Bool) {
      let item = NSMenuItem(title: title, action: #selector(pickSource(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = value
      item.state = on ? .on : .off
      menu.addItem(item)
    }
    var tvs = AppleTV.devices().map(\.localizedName)
    if Source.isChosen, !tvs.contains(Source.deviceName) { tvs.insert(Source.deviceName, at: 0) }
    for tv in tvs { add(tv, "tv:\(tv)", on: Source.simulatorUDID == nil && tv == Source.deviceName) }
    menu.addItem(.separator())
    let simulators = SimBridge.bootedAppleTVs()
    for simulator in simulators {
      add(simulator["name"] ?? "Apple TV", "sim:\(simulator["udid"] ?? "")", on: Source.simulatorUDID == simulator["udid"])
    }
    if simulators.isEmpty {
      let none = NSMenuItem(title: "No Apple TV simulator is running", action: nil, keyEquivalent: "")
      none.isEnabled = false
      menu.addItem(none)
    }
  }

  @objc func pickSource(_ sender: NSMenuItem) {
    guard let value = sender.representedObject as? String else { return }
    if value.hasPrefix("sim:") { switchSource(simulator: String(value.dropFirst(4))) }
    else { switchSource(simulator: nil, tv: String(value.dropFirst(3))) }
  }

  func sourceList() -> [String] {
    var tvs = AppleTV.devices().map(\.localizedName)
    if Source.isChosen, !tvs.contains(Source.deviceName) { tvs.insert(Source.deviceName, at: 0) }
    return tvs.map { "\(Source.simulatorUDID == nil && $0 == Source.deviceName ? "*" : "")tv \($0)" }
      + SimBridge.bootedAppleTVs().map { "\(Source.simulatorUDID == $0["udid"] ? "*" : "")sim \($0["udid"] ?? "") \($0["name"] ?? "")" }
  }

  func chooseSource(_ kind: String, _ wanted: String?, _ respond: @escaping (String) -> Void) {
    if capture?.recordingURL != nil { return respond("error stop recording before changing the source") }
    switch kind {
    case "tv":
      var name = wanted
      if let wanted, wanted != Source.deviceName {
        let found = AppleTV.devices().map(\.localizedName)
        guard let match = found.first(where: { $0.caseInsensitiveCompare(wanted) == .orderedSame }) else {
          return respond("error no Apple TV called \(wanted)" + (found.isEmpty ? "" : ": found \(found.joined(separator: ", "))"))
        }
        name = match
      }
      switchSource(simulator: nil, tv: name)
    case "sim":
      let running = SimBridge.bootedAppleTVs()
      let match = wanted.map { w in running.first { $0["udid"]?.caseInsensitiveCompare(w) == .orderedSame || ($0["name"] ?? "").localizedCaseInsensitiveContains(w) } } ?? running.first
      guard let udid = match?["udid"] else {
        return respond(running.isEmpty ? "error no Apple TV simulator is running" : "error no running simulator matches \(wanted ?? "")")
      }
      switchSource(simulator: udid)
    default:
      return respond("error usage: source [tv [name] | sim [udid or name]]")
    }
    let started = Date()
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
      guard let self else { return timer.invalidate() }
      if let capture = self.capture, capture.hasFrame {
        timer.invalidate()
        respond("ok \(capture.name)")
      } else if Date().timeIntervalSince(started) > 10 {
        timer.invalidate()
        respond("ok \(self.capture?.name ?? Source.deviceName), but it has sent no picture yet: is it asleep? Try: tvcap wake")
      }
    }
  }

  func switchSource(simulator udid: String?, tv: String? = nil) {
    if udid == Source.simulatorUDID, tv == nil || tv == Source.deviceName, capture != nil { return }
    if capture?.recordingURL != nil { return flash("Stop recording before changing the source") }
    Prefs.simulator = udid
    Source.simulatorUDID = udid
    if let tv {
      Prefs.deviceName = tv
      Source.deviceName = tv
    }
    capture?.stop()
    capture = nil
    remote.stop()
    remote.simulator = nil
    tvAsleep = false
    stillSince = nil
    checkedPairing = false
    lastSimulatorCheck = .distantPast
    if window != nil {
      connecting.reset()
      connecting.wantsLayer = true
      connecting.layer?.backgroundColor = NSColor.black.cgColor
      connecting.title.stringValue = "Connecting…"
      connecting.alphaValue = 1
      connecting.isHidden = false
    }
    connect()
  }
}
