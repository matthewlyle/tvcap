# TVCap

Mirror, capture and control an Apple TV or a tvOS simulator from a Mac.

TVCap shows your Apple TV, or a running tvOS simulator, live in a window, takes screenshots and recordings, edits and exports them, and works as a remote. Every button is also a `tvcap` command, so scripts can drive a real Apple TV or a simulator.

**[Download TVCap](https://github.com/matthewlyle/tvcap/releases/latest/download/TVCap.dmg)** · [Guide](https://tvcap.pages.dev)

## Requirements

- macOS 26 or later, on an Apple silicon Mac
- An Apple TV on the same network, or Xcode with a tvOS simulator
- Xcode, only if the Apple TV's picture doesn't appear by itself
- Optional: ffmpeg, for GIFs and `tvcap frames`

## Setup

1. Open the download and drag TVCap to Applications.
2. Open TVCap and allow the camera and microphone. macOS delivers the TV's picture and sound through those permissions.
3. Pair the remote when TVCap asks: type the code shown on the TV.

If no picture appears, pair the Apple TV with the Mac once in Xcode, under Window › Devices and Simulators.

For the `tvcap` command, choose TVCap › Install Command Line Tool.

## Building from source

| Command | What it does |
|---|---|
| `./build.sh` | Builds `TVCap.app` here. Signs ad hoc unless `local.env` names a certificate (see `local.env.example`) |
| `./test.sh` | Runs the unit tests (`swift test`) and the `tvcap` command's tests against a stand-in for the app |
| `./release.sh` | Signs with a Developer ID, makes the DMG, notarizes and staples it into `release/` |
| `site/build.sh` | Makes `site/dist`, the folder that deploys to Cloudflare Pages |

Needs Xcode 26 and a relocatable Python 3.13 (`mise install python@3.13`). `build.sh` assembles the bundled Python from `Resources/requirements.txt` the first time; delete `python-bundle/` to rebuild it. The package also opens in Xcode (`open Package.swift`).

## Layout

| Folder | Holds |
|---|---|
| `Sources/TVCap/App` | Launch arguments, the app delegate, menus, and the socket that answers `tvcap` commands |
| `Sources/TVCap/Capture` | The picture: capture from an Apple TV or simulator, recording, the Metal preview and its frame pacing |
| `Sources/TVCap/Remote` | The Apple TV's remote, through the bundled pyatv helper (`Resources/remote.py`) |
| `Sources/TVCap/Simulator` | A tvOS simulator's picture and remote |
| `Sources/TVCap/Editor` | The editor: backdrops, annotations, trimming and export |
| `Sources/TVCap/Macros` | Recorded runs of presses, and app shortcuts |
| `Sources/TVCap/Interface` | Windows and shared controls |
| `Sources/SimBridge` | Objective-C that calls Xcode's private simulator frameworks |
| `Tests` | `swift test`, and `Tests/cli.sh` for the `tvcap` script |
| `tvcap` | The command line tool, a shell script that talks to the app over a Unix socket |

[How TVCap works](docs/ARCHITECTURE.md) explains the design. [AGENTS.md](AGENTS.md) is for AI agents using or changing TVCap.

Simulator support uses Xcode's private CoreSimulator and SimulatorKit frameworks, tested with Xcode 26. A later Xcode may break it until TVCap is updated.

## Licence

[MIT](LICENSE). The app bundles Python and pyatv; see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
