#!/bin/bash
# Runs the unit tests, then the command line tests against a stand-in for the app.
set -euo pipefail
cd "$(dirname "$0")"
if OUT="$(swift test 2>&1)"; then
  echo "ok: $(echo "$OUT" | grep -oE 'Executed [0-9]+ tests' | tail -1 | grep -oE '[0-9]+') unit tests passed"
else
  echo "$OUT" | grep -E "error|failed" >&2
  exit 1
fi
Tests/cli.sh
