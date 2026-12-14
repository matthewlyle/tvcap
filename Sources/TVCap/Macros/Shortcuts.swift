import AppKit

struct Shortcut: Codable {
  var name: String
  var open: String
  var key: String?
}


func loadShortcuts() -> [Shortcut] {
  if !FileManager.default.fileExists(atPath: Paths.shortcuts.path) {
    let defaults: [Shortcut] = []
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    try? encoder.encode(defaults).write(to: Paths.shortcuts)
  }
  return (try? Data(contentsOf: Paths.shortcuts)).flatMap { try? JSONDecoder().decode([Shortcut].self, from: $0) } ?? []
}

struct ShortcutLook {
  let title: String, kind: String

  init(_ shortcut: Shortcut) {
    let kinds: Set = ["Movie", "Episode", "Show", "Season", "Album", "Artist", "Track", "Playlist", "Play"]
    let parts = shortcut.name.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.count == 2, kinds.contains(parts[0]) {
      (title, kind) = (parts[1], parts[0])
    } else {
      (title, kind) = (shortcut.name, shortcut.open.contains("://") ? "Link" : "App")
    }
  }
}
