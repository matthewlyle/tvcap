import AppKit

struct Macro: Codable {
  struct Step: Codable {
    var action: String
    var key: String
    var t: Double
  }
  var app: String?
  var link: String?
  var wait: Double?
  var steps: [Step]
}


final class Macros {
  private(set) var recording: [Macro.Step]?
  private var recordingStarted = Date()
  private var generation = 0
  private(set) var isPlaying = false
  var tightensTiming: Bool {
    get { UserDefaults.standard.bool(forKey: "tightensMacroTiming") }
    set { UserDefaults.standard.set(newValue, forKey: "tightensMacroTiming") }
  }

  var names: [String] {
    let files = (try? FileManager.default.contentsOfDirectory(at: Paths.macros, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
  }

  func load(_ name: String) -> Macro? {
    (try? Data(contentsOf: Paths.macros.appendingPathComponent("\(name).json"))).flatMap { try? JSONDecoder().decode(Macro.self, from: $0) }
  }

  func startRecording() {
    recording = []
    recordingStarted = Date()
  }

  func note(_ action: String, _ key: String) {
    guard recording != nil, !isPlaying else { return }
    recording?.append(.init(action: action, key: key, t: Date().timeIntervalSince(recordingStarted)))
  }

  func stopRecording() -> [Macro.Step]? {
    defer { recording = nil }
    return recording
  }

  func save(_ macro: Macro, as name: String) throws {
    try FileManager.default.createDirectory(at: Paths.macros, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(macro).write(to: Paths.macros.appendingPathComponent("\(name).json"))
  }

  func schedule(_ macro: Macro) -> [(at: Double, step: Macro.Step)] {
    var result: [(Double, Macro.Step)] = []
    var shift = 0.0
    var previous: Macro.Step?
    for step in macro.steps {
      if tightensTiming, let previous, step.action != "up" {
        let gap = step.t - previous.t
        if gap > 0.35 { shift += gap - 0.35 }
      }
      result.append((step.t - shift, step))
      previous = step
    }
    let start = result.first?.0 ?? 0
    return result.map { ($0.0 - start, $0.1) }
  }

  func play(_ macro: Macro, perform: @escaping (Macro.Step) -> Void, launch: @escaping (String) -> Void, done: @escaping (Bool) -> Void) {
    stop()
    let run = generation
    isPlaying = true
    finish = done
    var delay = 0.0
    if let link = macro.link {
      launch(link)
      delay = macro.wait ?? 6
    } else if let app = macro.app {
      perform(.init(action: "tap", key: "home", t: 0))
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [self] in if generation == run { launch(app) } }
      delay = macro.wait ?? 4
    }
    let steps = schedule(macro)
    for (at, step) in steps {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay + at) { [self] in if generation == run { perform(step) } }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay + (steps.last?.at ?? 0) + 0.3) { [self] in
      guard generation == run else { return }
      isPlaying = false
      finish = nil
      done(true)
    }
  }

  private var finish: ((Bool) -> Void)?

  func stop() {
    generation += 1
    isPlaying = false
    let stopped = finish
    finish = nil
    stopped?(false)
  }
}
