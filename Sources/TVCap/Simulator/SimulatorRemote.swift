import Foundation

protocol SimulatorDevice: AnyObject {
  var udid: String { get }
  var name: String { get }
  var isBooted: Bool { get }
  func button(_ code: UInt32, down: Bool)
  func touch(_ phase: Int32, x: Double, y: Double)
}

final class SimulatorRemote {
  let bridge: SimulatorDevice
  let queue = DispatchQueue(label: "tvcap.simremote")
  static let buttons: [String: UInt32] = [
    "select": 0x190, "menu": 0x191, "home": 0x192, "top_menu": 0x192, "play_pause": 0x194,
    "volume_up": 0x195, "volume_down": 0x196, "siri": 0x193,
  ]
  /// A simulator's remote has no arrow buttons.
  static let arrows: [String: (dx: Double, dy: Double)] = ["up": (0, -0.2), "down": (0, 0.2), "left": (-0.2, 0), "right": (0.2, 0)]

  var wait: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
  var simctl: ([String]) -> (ok: Bool, output: Data) = SimulatorRemote.runSimctl

  init(_ bridge: SimulatorDevice) { self.bridge = bridge }

  func button(_ down: Bool, _ key: String) {
    queue.async { [self] in
      if let code = Self.buttons[key] { bridge.button(code, down: down) }
      else if down, let arrow = Self.arrows[key] { swipe(from: (0.5 - arrow.dx / 2, 0.5 - arrow.dy / 2), by: arrow, seconds: 0.1) }
    }
  }

  private func swipe(from start: (x: Double, y: Double), by delta: (dx: Double, dy: Double), seconds: Double) {
    let steps = max(4, Int(seconds / 0.012))
    bridge.touch(0, x: start.x, y: start.y)
    for step in 1...steps {
      wait(seconds / Double(steps))
      let t = Double(step) / Double(steps)
      bridge.touch(1, x: min(max(start.x + delta.dx * t, 0), 1), y: min(max(start.y + delta.dy * t, 0), 1))
    }
    bridge.touch(2, x: min(max(start.x + delta.dx, 0), 1), y: min(max(start.y + delta.dy, 0), 1))
  }

  static func runSimctl(_ arguments: [String]) -> (ok: Bool, output: Data) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = ["simctl"] + arguments
    let out = Pipe()
    process.standardOutput = out
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return (false, Data()) }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus == 0, data)
  }

  /// Call on `queue`.
  func run(_ command: String) -> String {
    let words = command.split(separator: " ").map(String.init)
    guard bridge.isBooted else { return "error \(bridge.name) isn't running" }
    switch words.first {
    case "press":
      var sent: [String] = []
      for word in words.dropFirst() {
        let parts = word.split(separator: ":").map(String.init)
        guard let key = parts.first else { continue }
        let action = parts.count > 1 ? parts[1] : ""
        let at = Date().timeIntervalSince1970
        if let code = Self.buttons[key] {
          for _ in 0..<(action == "double" ? 2 : 1) {
            bridge.button(code, down: true)
            wait(action == "hold" ? 1 : 0.06)
            bridge.button(code, down: false)
            wait(0.06)
          }
        } else if let arrow = Self.arrows[key] {
          swipe(from: (0.5 - arrow.dx / 2, 0.5 - arrow.dy / 2), by: arrow, seconds: 0.1)
          wait(0.12)
        } else {
          return "error \(key) isn't available on a simulator"
        }
        sent.append("\(word)=\(String(format: "%.3f", at))")
      }
      return "ok " + sent.joined(separator: " ")
    case "launch" where words.count == 2:
      return simctl(["launch", bridge.udid, words[1]]).ok ? "ok" : "error couldn't open \(words[1])"
    case "apps":
      let listed = simctl(["listapps", bridge.udid])
      guard listed.ok, let plist = try? PropertyListSerialization.propertyList(from: listed.output, format: nil) as? [String: [String: Any]] else {
        return "error couldn't list the simulator's apps"
      }
      let apps = plist.compactMap { id, info -> [String: String]? in
        guard let name = (info["CFBundleDisplayName"] ?? info["CFBundleName"]) as? String else { return nil }
        return ["id": id, "name": name]
      }.sorted { $0["name"]!.lowercased() < $1["name"]!.lowercased() }
      guard let json = try? JSONSerialization.data(withJSONObject: apps, options: [.sortedKeys]) else { return "error couldn't list the simulator's apps" }
      return "ok " + String(decoding: json, as: UTF8.self)
    case "swipe" where words.count == 6:
      let n = words.dropFirst().compactMap(Double.init)
      guard n.count == 5 else { return "error bad swipe" }
      swipe(from: (n[0] / 1000, n[1] / 1000), by: ((n[2] - n[0]) / 1000, (n[3] - n[1]) / 1000), seconds: max(n[4] / 1000, 0.05))
      return "ok"
    case "text":
      return "error typing text isn't available on a simulator"
    case "keepalive", "wake", "quit":
      return "ok"
    case "power":
      return "ok on"
    case "paired":
      return "ok yes \(bridge.udid)"
    case "pair":
      return "error a simulator needs no pairing"
    default:
      return "error unknown command: \(command)"
    }
  }
}
