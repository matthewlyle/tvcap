#!/bin/bash
# Tests the `tvcap` command against a stand-in for the app.
set -uo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
export TVCAP_DATA="$WORK"
export TVCAP_NO_LAUNCH=1
export TVCAP_BIN="$(swift build --show-bin-path)/TVCap"
[ -x "$TVCAP_BIN" ] || swift build >/dev/null 2>&1
trap 'kill "$SERVER" 2>/dev/null; rm -rf "$WORK"' EXIT

/usr/bin/python3 - "$WORK" <<'PY' &
import os, socket, sys
work = sys.argv[1]
replies = {
    "status": "ok device=Test fps=60 recording=-",
    "source": "ok *tv Living Room ; sim AAAA Test TV",
    "source sim Test": "ok Test TV",
    "wake": "ok",
    "apps": "ok com.a\tAlpha\x1fcom.b\tBeta",
    "pair 1234": "error That code didn't match.",
}
server = socket.socket(socket.AF_UNIX)
server.bind(os.path.join(work, "tvcap.sock"))
server.listen(8)
while True:
    client, _ = server.accept()
    line = client.makefile().readline().strip()
    with open(os.path.join(work, "received"), "a") as log:
        log.write(line + "\n")
    client.sendall((replies.get(line, "ok") + "\n").encode())
    client.close()
PY
SERVER=$!
disown
for _ in $(seq 50); do [ -S "$WORK/tvcap.sock" ] && break; sleep 0.1; done
[ -S "$WORK/tvcap.sock" ] || { echo "the stand-in server did not start"; exit 1; }

failures=0; checks=0
check() { # check <what> <expected> <actual>
  checks=$((checks + 1))
  if [ "$2" != "$3" ]; then failures=$((failures + 1)); printf 'FAIL %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"; fi
}
last() { tail -1 "$WORK/received"; }

check "status prints the app's reply" "ok device=Test fps=60 recording=-" "$(./tvcap status)"
check "source lists one source a line" "$(printf 'ok *tv Living Room\nsim AAAA Test TV')" "$(./tvcap source)"
check "source passes its arguments on" "ok Test TV" "$(./tvcap source sim Test)"
check "which the app receives as typed" "source sim Test" "$(last)"
check "wake succeeds" "ok" "$(./tvcap wake)"
check "apps prints one app a line" "$(printf 'ok com.a\tAlpha\ncom.b\tBeta')" "$(./tvcap apps)"
check "key passes its keys on" "key down down select" "$(./tvcap key down down select >/dev/null; last)"
check "scrub close closes playback" "slowmo close" "$(./tvcap scrub close >/dev/null; last)"
./tvcap pair 1234 >"$WORK/out" 2>&1; check "an error reply fails the command" "1" "$?"
check "and is printed" "error That code didn't match." "$(cat "$WORK/out")"
./tvcap nonsense >/dev/null 2>&1; check "an unknown command exits 64" "64" "$?"
check "and prints the usage" "1" "$(./tvcap nonsense 2>&1 >/dev/null | grep -c '^  tvcap show')"
check "help --json is a list of commands" "show" "$(./tvcap help --json | jq -r '.[0].name')"
dispatched="$(sed -n '/^case "\${1:-}" in/,/^esac/p' tvcap | grep -oE '^  [a-z|-]+\)' | tr -d ' )' | tr '|' '\n' | grep -vE '^(slowmo|-h|--help)$' | sort -u)"
listed="$(./tvcap help --json | jq -r '.[].name | split(" ")[0]' | sort -u)"
check "every dispatched command is in the command table" "" "$(comm -23 <(echo "$dispatched") <(echo "$listed") | tr '\n' ' ')"
check "and every command in the table is dispatched" "" "$(comm -13 <(echo "$dispatched") <(echo "$listed") | tr '\n' ' ')"
check "a path with spaces reaches the app whole" "shot $PWD/my shots/a.png" "$(./tvcap shot "my shots/a.png" >/dev/null; last)"
check "a command missing its argument prints the usage" "64" "$(./tvcap shot >/dev/null 2>&1; echo $?)"

if [ "$failures" = 0 ]; then echo "ok: $checks command line checks passed"; else echo "$failures of $checks command line checks failed"; exit 1; fi
