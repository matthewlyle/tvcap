import AppKit

enum Prefs {
  private static var d: UserDefaults { .standard }

  static var deviceName: String {
    get { d.string(forKey: "deviceName") ?? "Apple TV" }
    set { d.set(newValue, forKey: "deviceName") }
  }
  static var hasDeviceName: Bool { d.string(forKey: "deviceName") != nil }
  static var simulator: String? {
    get { d.string(forKey: "simulator") }
    set { d.set(newValue, forKey: "simulator") }
  }
  static var atvIdentifiers: [String: String] {
    get { d.dictionary(forKey: "atvIdentifiers") as? [String: String] ?? [:] }
    set { d.set(newValue, forKey: "atvIdentifiers") }
  }
  static var capturesDir: URL {
    get { d.string(forKey: "capturesDir").map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/TVCap") }
    set { d.set(newValue.path, forKey: "capturesDir") }
  }
  static var smoothsMotion: Bool {
    get { d.bool(forKey: "smoothsMotion") }
    set { d.set(newValue, forKey: "smoothsMotion") }
  }
  static var showsSidebar: Bool {
    get { d.object(forKey: "showsSidebar") as? Bool ?? true }
    set { d.set(newValue, forKey: "showsSidebar") }
  }
  static var sidebarTab: Int {
    get { d.integer(forKey: "sidebarTab") }
    set { d.set(newValue, forKey: "sidebarTab") }
  }
}
