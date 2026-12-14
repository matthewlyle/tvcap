# How TVCap works

TVCap is one AppKit app, a Python helper it runs, and a shell script that talks to the app.

```
 tvcap (shell script) ──one line──▶ tvcap.sock ──▶ Command table ──▶ AppDelegate
                                                                       │
            ┌──────────────────────────────┬───────────────────────────┤
            ▼                              ▼                           ▼
        Capture                         Remote                    EditorWindow
   picture + recording              key presses, apps          annotate, trim, export
     │            │                  │             │
 Apple TV     simulator          Apple TV      simulator
 (AVCapture)  (SimBridge)     (remote.py/pyatv) (SimBridge)
```

## The picture

macOS offers a paired Apple TV as a capture device, the same way it offers a camera, which is
why TVCap needs camera permission. `Capture` (`Sources/TVCap/Capture`) opens it with
AVFoundation and hands every frame to two places: the preview, and a recording if one is running.

- **Preview.** `MetalPreviewView` draws frames with Metal. In low-delay mode it shows each frame
  as it arrives. With Smooth Motion on, `FramePacer` holds frames a few hundredths of a second
  and releases them at the TV's own rhythm, which hides the bunching AirPlay adds.
- **Recording.** An `AVAssetWriter` on the capture queue. A screen that stops changing sends
  no frames, so the last frame is repeated to keep the movie's length honest.

A tvOS simulator is the other source. `SimBridge` (Objective-C) reads the simulator's screen
surface and sends it button and touch events through CoreSimulator and SimulatorKit. Those are
Xcode's private frameworks: every call is guarded, and a future Xcode that changes them makes
simulators unavailable, nothing worse. `SimulatorFrames` turns the surface into frames shaped
like the Apple TV's, so the rest of the app doesn't care which source it has.

## The remote

An Apple TV is driven by [pyatv](https://pyatv.dev). The app runs `Resources/remote.py` with
the Python bundled inside the app and talks to it over `remote.sock`. `Remote`
(`Sources/TVCap/Remote`) keeps one stream open for button down and up events, so a held key
feels held, and sends everything that needs a reply (apps, wake, pairing) on separate
connections so a slow one never delays a key.

A simulator is driven by `SimulatorRemote`, which answers the same commands through `SimBridge`
and `simctl`.

## Commands

`tvcap` is a shell script. It starts the app if needed, writes one line to `tvcap.sock`, and
prints the one-line reply: `ok …` or `error …`, with a non-zero exit on an error.

Every command is one entry in `Command.all` (`Sources/TVCap/App/Commands.swift`): its name,
arguments, a summary and the code that runs it. The app dispatches from that table, and
`tvcap help` and `tvcap help --json` print it, so the list cannot drift from the behaviour.
A few commands (`rec <seconds>`, `frames`, `latency`, `stop`, `list`) are carried out by the
script from other commands; they are in the table without code. `Tests/cli.sh` checks the
script and the table name the same commands.

To add a command: add an entry to `Command.all`, and a matching line to the `case` in `tvcap`.

## The editor

`EditorWindow` opens a screenshot or a recording. `Composition` is the whole edit as a value
(backdrop, frame, marks), so undo is a list of earlier values. `EditorCanvas` draws it and
handles the mouse; `VideoExport` renders it over every frame of a trimmed clip.
`tvcap editor <change>` makes the same edits as the mouse does.

## Where state lives

- `Launch`: how this run was started (mode, sockets, idle limit).
- `Source`: which Apple TV or simulator is in use.
- `Prefs`: settings kept in user defaults.
- `Paths`: files. The app's own data is in `~/Library/Application Support/TVCap`.
- `AppDelegate`: owns the capture, the remote and the windows. Its extensions are split by
  area: `+Capturing`, `+Window`, `+Sources`, `+Menus`, `+Commands`, `+Actions`.

UI and recording state change on the main thread. Frames arrive on the capture queue;
`Capture` is the only type that crosses between the two.
