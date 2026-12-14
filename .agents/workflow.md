# tvcap: agent workflow

What the shared `work-issue` and `github-issue` skills need to know about this repo. The process
lives in those skills; only what's specific to tvcap lives here. `AGENTS.md` has the code rules.

## Repo

- GitHub `matthewlyle/tvcap`, owned by `matthewlyle`; checkout `~/src/tvcap`; worktrees under
  `~/.herdr/worktrees/tvcap/`. No CI, so there are no checks to wait for before a merge.
- The repo is public. Commits, PRs, issues and comments carry no names of people, machines or
  media, no home folder paths and no screenshots of the owner's TV. The checkout's git config
  already holds the noreply commit identity; don't change it.

## Per issue

- No port. A simulator only when the issue needs one (see below).
- Worker task: `Issue <n>.` Reviewer task: `PR <pr>, issue <n>.`
- Worktree setup: `ln -s ~/src/tvcap/python-bundle python-bundle`, so `build.sh` doesn't download
  and assemble a second Python. Skip it when the issue changes `make-python.sh` or
  `Resources/requirements.txt`.
- Lite fits a one-line copy, constant or reply-text fix, not capture, pacing, remote or editor work.
- A change to `AGENTS.md` or `.agents/` is never lite: it goes to the owner as Human.

## Build, check, look

- Verify: `./build.sh` prints `built …/TVCap.app`, then `./test.sh` prints
  `ok: <n> unit tests passed` and `ok: <n> command line checks passed`. The command line checks
  run against a stand-in and never start the app.
- A change to a command adds or updates its case in `Tests/cli.sh`; logic that needs no Apple TV
  gets a unit test in `Tests/TVCapTests`.
- Agents never launch `TVCap.app`, never run a `tvcap` command outside `test.sh` (most start the
  app) and never touch `/Applications`. A running TVCap takes the Apple TV's picture and sound
  away from whoever is watching it. Anything you'd need to see or hear goes under
  **Not checked:** with exact steps for the owner.
- Checks line: `build.sh, test.sh`.

## Commits, PRs, merging

- Merge: `gh pr merge <pr> -R matthewlyle/tvcap --squash`.
- Releases: the owner signs, notarizes and publishes with `release.sh`.
- A PR that conflicts with `main` only because another PR touched the same lines is the
  reviewer's to fix: merge `origin/main` into the branch, keep both sides, re-run the verify steps
  and push. Any other conflict is a Fix.
- Off limits: `release.sh`, the version keys in `Resources/Info.plist`, `site/` (the owner writes
  its copy), `local.env`.

## Issues

- Areas: `Capture`, `Remote`, `Macros`, `Inspect`, `Editor`, `Simulator`, `Pairing`,
  `Command line`, `Settings`, `Build`, or `App-wide`.
- Where: `` - Remote › element — `Sources/TVCap/path/File.swift:123` ``.
- Steps start from a fresh launch and name the source (Apple TV or simulator) and the input
  (keyboard, pointer, `tvcap` command).
- Criteria like "`tvcap formats` on a simulator prints one `error …` line and exits 1".
- Reproduced label: `verified: app`.
