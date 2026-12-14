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

This repository holds releases only. TVCap is free to use under the [MIT licence](LICENSE).
