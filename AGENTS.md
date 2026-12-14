# AGENTS.md

Guidance for AI coding agents, both for working on this code and for using TVCap as a tool.

## Using TVCap

`tvcap help --json` lists every command with its arguments. Each command prints one line,
`ok …` or `error …`, and exits non-zero on an error, so check the exit code.

- Start with `tvcap status`. It names the source in use. On launch the app may pick any
  running simulator, including one another session is using: check before sending a key.
- `tvcap source` lists Apple TVs and running simulators; `tvcap source sim <name|udid>` or
  `tvcap source tv [name]` switches.
- To see the screen, `tvcap shot out.png 960` and read the image. Do this before and after
  pressing keys rather than assuming where focus is.
- `tvcap key down down select` sends presses in order. `:hold` and `:double` modify one.
- While the window is frontmost the Mac's keyboard is the remote. Launch with `open -g` and
  avoid `tvcap show` when a person is typing on the same Mac.
- `tvcap pair` puts a code on the TV and a window on screen every time it runs. Never call
  it to probe.
- A real Apple TV may be in use by someone. Prefer a simulator for anything exploratory.

## Working on the code

- Build with `./build.sh`, test with `./test.sh`. Both must pass before a commit.
- Read `docs/ARCHITECTURE.md` first. It says where each kind of change goes.
- A new command is one entry in `Sources/TVCap/App/Commands.swift` and one `case` line in
  `tvcap`. Keep the one-line `ok`/`error` reply.
- One main type per file, named after it. Put logic that needs no Apple TV where it can be
  unit tested, as `FramePacer` and `SimulatorRemote` are.
- Comments say why, not what, and describe the code as it is now.
- Don't press keys on a real Apple TV to test. Create a throwaway simulator
  (`xcrun simctl create`), switch to it with `tvcap source sim`, and delete it afterwards.
- `release.sh` signs and notarizes with the maintainer's Developer ID. Don't run it.
