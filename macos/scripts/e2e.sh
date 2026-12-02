#!/bin/bash
# Smoke e2e: launch the built app against a throwaway repo (with tags, a branch and a dirty file)
# on every tab, and fail if it crashes or shows no window. Usage: scripts/e2e.sh "<path to Meow Git.app>"
set -euo pipefail
APP=${1:?path to Meow Git.app}
BIN="$APP/Contents/MacOS/Meow Git"
T=$(mktemp -d); trap 'pkill -f "$BIN" 2>/dev/null || true; rm -rf "$T"' EXIT
R="$T/e2e-repo"; mkdir "$R"; cd "$R"
git init -q -b main; git config user.email e2e@example.com; git config user.name e2e
echo one > a.txt; git add .; git commit -qm "first"; git tag v1
echo two > a.txt; git commit -qam "second"; git tag v2; git tag v2-rc
git checkout -qb feature; echo three > b.txt; git add .; git commit -qm "feature work"; git checkout -q main
echo dirty >> a.txt; echo new > c.txt

fail() { echo "E2E FAIL: $*"; exit 1; }
for args in "" "--tab changes --select-file" "--tab files --select-first" "--select-first"; do
  pkill -f "$BIN" 2>/dev/null || true; sleep 1
  # shellcheck disable=SC2086
  "$BIN" --open "$R" $args >"$T/out.log" 2>&1 &
  PID=$!
  WINDOWS=0
  for _ in $(seq 1 20); do   # the window can take a few seconds to appear
    sleep 1
    kill -0 $PID 2>/dev/null || { cat "$T/out.log"; fail "app exited early for args: '$args'"; }
    WINDOWS=$(osascript -e 'tell application "System Events" to count windows of (first process whose unix id is '$PID')' 2>/dev/null || echo 0)
    [ "${WINDOWS:-0}" -ge 1 ] && break
  done
  [ "${WINDOWS:-0}" -ge 1 ] || fail "no window for args: '$args'"
  sleep 2; kill -0 $PID 2>/dev/null || fail "app crashed after opening for args: '$args'"
  echo "ok: '$args' (pid $PID, windows $WINDOWS)"
  kill $PID 2>/dev/null || true; wait $PID 2>/dev/null || true
done
# a crash would leave a fresh report
if find ~/Library/Logs/DiagnosticReports -name 'Meow Git*' -mmin -3 2>/dev/null | grep -q .; then fail "crash report found"; fi
echo "E2E PASS"
