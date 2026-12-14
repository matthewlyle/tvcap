import AppKit

//   TVCap [serve] [--device <AirPlay name>] [--sim <udid>] [--atv <pyatv id>] [--socket <path>] [--idle <seconds>]
//   TVCap list
//   TVCap commands [--json]

if Launch.mode == "commands" {
  print(Launch.arguments.contains("--json") ? Command.json : Command.help)
  exit(0)
}

AppleTV.allowDiscovery()
if Launch.mode == "list" {
  RunLoop.current.run(until: Date().addingTimeInterval(4))
  for device in AppleTV.devices() { print(device.localizedName) }
  exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
