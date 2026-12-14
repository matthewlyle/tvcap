import Foundation

enum Launch {
  static let arguments = Array(CommandLine.arguments.dropFirst())
  static let mode = arguments.first.flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "window"

  static func option(_ flag: String) -> String? {
    guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
    return arguments[i + 1]
  }

  static let socketPath = option("--socket") ?? Paths.data.appendingPathComponent("tvcap.sock").path
  static let remoteSocketPath = Paths.data.appendingPathComponent("remote.sock").path
  static let idleLimit = TimeInterval(option("--idle") ?? "900") ?? 900
}

enum Paths {
  static let data: URL = {
    let files = FileManager.default
    let dir = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TVCap")
    try? files.createDirectory(at: dir, withIntermediateDirectories: true)
    // Older builds kept these beside the app.
    let beside = Bundle.main.bundleURL.deletingLastPathComponent()
    for name in ["macros", "shortcuts.json"] {
      let old = beside.appendingPathComponent(name), new = dir.appendingPathComponent(name)
      if !files.fileExists(atPath: new.path), files.fileExists(atPath: old.path) { try? files.copyItem(at: old, to: new) }
    }
    return dir
  }()
  static let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Resources")
  static let python = resources.appendingPathComponent("python/bin/python3")
  static let macros = data.appendingPathComponent("macros")
  static let shortcuts = data.appendingPathComponent("shortcuts.json")
  static var captures: URL { Prefs.capturesDir }
}

enum Source {
  static var deviceName = Launch.option("--device") ?? Prefs.deviceName
  static var isChosen: Bool { Prefs.hasDeviceName || Launch.option("--device") != nil }
  static var remoteTarget: String { Launch.option("--atv") ?? Prefs.atvIdentifiers[deviceName] ?? "name:\(deviceName)" }
  static var simulatorUDID: String? = Launch.option("--sim") ?? Prefs.simulator
}

func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
