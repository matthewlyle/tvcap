import AppKit
import AVFoundation

struct Command {
  let name: String
  var usage = ""
  let summary: String
  var minimum = 0
  var hidden = false
  var run: ((Call) -> Void)?

  struct Call {
    let app: AppDelegate
    let capture: Capture
    let words: [String]
    let text: String
    let respond: (String) -> Void
    var url: URL { URL(fileURLWithPath: text) }
  }
}

extension Command {
  static let all: [Command] = [
    Command(name: "show", summary: "open the window (the keyboard drives the remote)") { $0.app.showWindow(); $0.respond("ok") },
    Command(name: "status", summary: "the source, its frame rate, and any recording under way") { call in
      let screen = call.app.preview?.video.displayLatency.map { String(format: " screen=%.1fms/max%.1fms", $0.median, $0.max) } ?? ""
      call.respond("ok device=\(call.capture.name) fps=\(call.capture.recentFPS)\(screen) recording=\(call.capture.recordingURL?.path ?? "-")")
    },
    Command(name: "source", usage: "[tv [name] | sim [name]]", summary: "list the sources, or switch to an Apple TV or a running tvOS simulator") { call in
      guard let kind = call.words.first else { return call.respond("ok " + call.app.sourceList().joined(separator: " ; ")) }
      call.app.chooseSource(kind, call.words.count > 1 ? call.words[1...].joined(separator: " ") : nil, call.respond)
    },

    Command(name: "shot", usage: "<out.png> [width]", summary: "save a screenshot", minimum: 1) { call in
      let width = call.words.count > 1 ? Double(call.words[call.words.count - 1]).map { CGFloat($0) } : nil
      let path = width == nil ? call.text : call.words.dropLast().joined(separator: " ")
      call.app.shot(to: URL(fileURLWithPath: path), width: width, copy: false, call.respond)
    },
    Command(name: "snap", usage: "<out.png>", summary: "save a screenshot as the window's button does, with the flash and sound", minimum: 1) { call in
      let app = call.app, url = call.url
      app.shutter()
      app.shot(to: url, width: nil, copy: false) { [weak app] reply in
        DispatchQueue.main.async {
          if reply.hasPrefix("ok") { app?.lastShot = url; app?.flash("Screenshot saved", action: "Edit…") { app?.openEditor(url) } }
          call.respond(reply)
        }
      }
    },
    Command(name: "rec", usage: "<seconds> <out.mov>", summary: "record for a fixed time", minimum: 2),
    Command(name: "rec start", usage: "<out.mov>", summary: "start recording; presses made meanwhile go to <out>.events.json", minimum: 1) {
      $0.capture.startRecording(to: $0.url, $0.respond)
    },
    Command(name: "rec stop", summary: "stop recording and finish the file") { $0.capture.stopRecording($0.respond) },
    Command(name: "gif", usage: "<in.mov>", summary: "make a GitHub-sized GIF next to the movie (needs ffmpeg)", minimum: 1) { call in
      makeGIFFile(from: call.url) { result in
        switch result {
        case .success(let gif): call.respond("ok \(gif.path)")
        case .failure(let error): call.respond("error \(error.localizedDescription)")
        }
      }
    },

    Command(name: "key", usage: "<key>[:hold|:double]…", summary: "remote presses: up down left right select menu home play_pause …", minimum: 1) {
      $0.app.press($0.words.joined(separator: " "), $0.respond)
    },
    Command(name: "type", usage: "<text>", summary: "type into the focused text field on the TV", minimum: 1) { $0.app.typeOnTV($0.text, $0.respond) },
    Command(name: "swipe", usage: "left|right|up|down", summary: "swipe on the clickpad", minimum: 1) { call in
      let moves: [String: (CGFloat, CGFloat)] = ["left": (-350, 0), "right": (350, 0), "up": (0, -350), "down": (0, 350)]
      guard let move = moves[call.words[0]] else { return call.respond("error swipe left, right, up or down") }
      call.app.swipe(move.0, move.1, duration: 0.2, call.respond)
    },
    Command(name: "launch", usage: "<bundle id>", summary: "open an app on the TV", minimum: 1) { $0.app.remote.send("launch \($0.words[0])", $0.respond) },
    Command(name: "apps", summary: "the TV's apps and their bundle ids") { call in
      call.app.loadApps { [weak app = call.app] in
        call.respond("ok " + (app?.installedApps ?? []).map { "\($0.id)\t\($0.name)" }.joined(separator: "\u{1F}"))
      }
    },
    Command(name: "wake", summary: "turn the TV on") { $0.app.remote.send("wake", $0.respond) },
    Command(name: "pair", usage: "[code]", summary: "pair the remote: shows a code on the TV, then takes it") { call in
      guard let code = call.words.first else { call.app.showPairing(); return call.respond("ok") }
      guard let pairing = call.app.pairing, pairing.window?.isVisible == true else { return call.respond("error start with: tvcap pair") }
      pairing.enter(code, call.respond)
    },
    Command(name: "macro list", summary: "the macros recorded in the window") { $0.respond("ok " + $0.app.macros.names.joined(separator: "\u{1F}")) },
    Command(name: "macro run", usage: "<name>", summary: "play a macro", minimum: 1) { $0.app.runMacro($0.text, $0.respond) },

    Command(name: "edit", usage: "<in.png|in.mov>", summary: "open a screenshot or recording in the editor", minimum: 1) { call in
      let url = call.url
      EditorWindow.show(url, covering: call.app.demo.isRecording ? call.app.window?.frame : nil) { opened in
        call.respond(opened ? "ok" : "error cannot open \(url.path)")
      }
    },
    Command(name: "editor", usage: "<change>",
            summary: "change the open capture: backdrop <name|none>, frame tv|rounded|flat, box|arrow|spotlight|blur x1 y1 x2 y2 [colour], label x y <text>, trim <start> <end>, play, undo, save, close",
            minimum: 1) { call in
      guard let editor = EditorWindow.front else { return call.respond("error no capture is open in the editor") }
      editor.run(call.words, call.respond)
    },
    Command(name: "scrub", usage: "<in.mov>|close", summary: "play a movie in the window, slowly or a frame at a time", minimum: 1) { call in
      if call.words[0] == "close" { call.app.closePlayback() } else { call.app.showPlayback(call.url) }
      call.respond("ok")
    },

    Command(name: "sidebar", usage: "remote|macros|inspect|off", summary: "show a sidebar tab, or hide the sidebar", minimum: 1) { call in
      let tabs: [String: Sidebar.Tab] = ["remote": .remote, "macros": .macros, "inspect": .inspect]
      if call.words[0] == "off" { call.app.setSidebar(shown: false) }
      else if let wanted = tabs[call.words[0]] { call.app.sidebar?.select(wanted); call.app.setSidebar(shown: true); call.app.refresh() }
      else { return call.respond("error sidebar remote|macros|inspect|off") }
      call.respond("ok")
    },
    Command(name: "panel", summary: "show the macros tab") { $0.app.toggleMacrosPanel(nil); $0.respond("ok") },
    Command(name: "palette", summary: "open the command palette") { $0.app.showPalette(); $0.respond("ok") },
    Command(name: "safearea", usage: "on|off", summary: "show or hide the safe area guide", minimum: 1) { call in
      call.app.preview?.overlay.showsSafeArea = call.words[0] == "on"
      call.app.refresh()
      call.respond("ok")
    },
    Command(name: "smooth", usage: "on|off", summary: "play frames evenly (about 0.1 s behind) or with the lowest delay", minimum: 1) { call in
      guard ["on", "off"].contains(call.words[0]) else { return call.respond("error smooth on|off") }
      call.app.setSmoothMotion(call.words[0] == "on")
      call.respond("ok")
    },

    Command(name: "pacing", usage: "[reset]", summary: "frame drops and pacing since the last `pacing reset`") { call in
      let c = call.capture.smoothness(reset: true), v = call.app.preview?.video.smoothness(reset: true)
      if call.words.first == "reset" { return call.respond("ok") }
      func describe(_ gaps: [Double]) -> String {
        let s = gaps.sorted()
        guard !s.isEmpty else { return "-" }
        return String(format: "p50=%.1f p95=%.1f max=%.1f", s[s.count / 2], s[min(s.count - 1, s.count * 95 / 100)], s.last!)
      }
      let late = (v?.gaps ?? []).filter { $0 > 1.5 * ((c.sentGaps.sorted().dropFirst(c.sentGaps.count / 2).first) ?? 1000) }.count
      let hold = call.app.preview?.video.smoothHold.map { String(format: " smooth hold=%.0fms", $0) } ?? " low-delay"
      call.respond("ok\(hold) frames=\(c.arrivalGaps.count + 1) captureDropped=\(c.dropped) previewSkipped=\(v?.skipped ?? 0) neverShown=\(v?.unpresented ?? 0) sent[\(describe(c.sentGaps))] arrived[\(describe(c.arrivalGaps))] shown[\(describe(v?.gaps ?? []))] shownLate=\(late)")
    },
    Command(name: "frames", usage: "<out.mov> [threshold]", summary: "frame cadence, and how long the screen took to react to each press (needs ffmpeg)", minimum: 1),
    Command(name: "latency", usage: "[n]", summary: "press n times and report reaction times (median, p90, max)"),
    Command(name: "keepalive", usage: "<ms>|off", summary: "keep the TV's Wi-Fi awake with a packet every <ms>", minimum: 1) {
      $0.app.remote.send("keepalive \($0.words[0])", $0.respond)
    },
    Command(name: "formats", summary: "the capture formats the TV offers") { call in
      guard let device = call.capture.device else { return call.respond("error a simulator has no stream formats") }
      let list = device.formats.map { f -> String in
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        let rates = f.videoSupportedFrameRateRanges.map { String(format: "%.0f-%.0f", $0.minFrameRate, $0.maxFrameRate) }
        return "\(f == device.activeFormat ? "*" : "")\(d.width)x\(d.height)@\(rates.joined(separator: ","))/\(f.mediaType.rawValue)"
      }
      call.respond("ok \(list.joined(separator: " ")) minFrameDuration=\(device.activeVideoMinFrameDuration.seconds)")
    },
    Command(name: "demo start", usage: "<out.mov>", summary: "record TVCap's own window, logging each command to <out>.commands.json", minimum: 1) { call in
      guard call.app.window?.isVisible == true else { return call.respond("error open the window first") }
      call.app.demo.start(around: NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) && !($0 is CommandPalette) }, to: call.url, call.respond)
    },
    Command(name: "demo stop", summary: "finish the demo recording") { $0.app.demo.stop($0.respond) },

    Command(name: "stop", summary: "quit TVCap"),
    Command(name: "list", summary: "the Apple TVs this Mac can see"),
    Command(name: "help", usage: "[--json]", summary: "this list, or the same as JSON"),
    Command(name: "slowmo", usage: "<in.mov>|close", summary: "the old name for scrub", minimum: 1, hidden: true) { call in
      if call.words[0] == "close" { call.app.closePlayback() } else { call.app.showPlayback(call.url) }
      call.respond("ok")
    },
    Command(name: "quit", summary: "quit, finishing any recording first", hidden: true) { $0.respond("ok"); $0.app.quit() },
  ]

  static func find(_ words: [String]) -> (command: Command, used: Int)? {
    if words.count > 1, let two = all.first(where: { $0.name == words[0] + " " + words[1] }) { return (two, 2) }
    return words.first.flatMap { first in all.first { $0.name == first } }.map { ($0, 1) }
  }

  static var help: String {
    let shown = all.filter { !$0.hidden }
    let width = shown.map { ($0.name + " " + $0.usage).count }.max() ?? 0
    return shown.map { command in
      let left = (command.name + " " + command.usage).padding(toLength: width, withPad: " ", startingAt: 0)
      return "  tvcap \(left)  \(command.summary)"
    }.joined(separator: "\n")
  }

  static var json: String {
    let list = all.filter { !$0.hidden }.map { ["name": $0.name, "usage": $0.usage, "summary": $0.summary, "arguments": "\($0.minimum)+"] }
    let data = (try? JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }
}
