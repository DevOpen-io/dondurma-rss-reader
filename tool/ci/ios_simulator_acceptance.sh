#!/usr/bin/env bash
# iOS Simulator runtime acceptance (CI VM, not a physical device).
#
# The gate: with the notification prompt left UNANSWERED, the app must still
# start, migrate and activate storage (finding D-6). Answering the prompt is
# tried afterwards, as separate scenarios, through the Simulator's
# accessibility tree; when that is not possible the run records it and the
# accept/deny scenarios stay untested. Nothing grants the permission ahead.
#
# Usage: ios_simulator_acceptance.sh <Runner.app> <out dir>
set -euo pipefail
app=$1
out=$2
bundle=io.devopen.dondurma
mkdir -p "$out"
log() { echo "[$(date -u +%H:%M:%S)] $*" | tee -a "$out/steps.txt"; }
fail() { log "FAIL: $*"; echo "$*" >> "$out/failures.txt"; }

udid=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
print(next(x['udid'] for k,v in d.items() if 'iOS' in k for x in v if x['name'].startswith('iPhone')))")
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
open -a Simulator --args -CurrentDeviceUDID "$udid" || true
sleep 10
plutil -lint "$app/PrivacyInfo.xcprivacy"

shot() { xcrun simctl io "$udid" screenshot "$out/$1.png" >/dev/null 2>&1 || true; }
launch() { xcrun simctl launch "$udid" "$bundle" | tee "$out/$1.txt" | awk -F': ' '{print $2}'; }
stop() { xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true; sleep 2; }
hive_dir() {
  local data
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  for _ in $(seq 60); do
    f=$(find "$data" -name settings.hive | head -1)
    [ -n "$f" ] && { dirname "$f"; return; }
    sleep 1
  done
  return 1
}
seed() { # <hive dir> <count>
  rm -f "$1/bookmarks.hive" "$1/bookmarks.lock"
  dart run tool/ci/seed_bookmark.dart "$1" "$2"
}
# Waits up to <seconds> for the SQLite archive to be activated with <n> live
# records and to pass integrity_check; prints the elapsed time.
db_ready() { # <hive dir> <n> <seconds>
  python3 - "$@" <<'EOF'
import os, sqlite3, sys, time
hive, n, limit = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
db = os.path.join(hive, 'feeds.hive.article-archive.db')
t0 = time.time()
while time.time() - t0 < limit:
    try:
        d = sqlite3.connect(f'file:{db}?mode=ro', uri=True)
        a = d.execute("SELECT v FROM meta WHERE k='activated'").fetchone()
        c = d.execute('SELECT count(*) FROM records WHERE tombstoned=0').fetchone()[0]
        ok = d.execute('PRAGMA integrity_check').fetchone()[0]
        d.close()
        if a == ('1',) and c >= n:
            print(f'activated records={c} integrity={ok} after={time.time()-t0:.1f}s')
            sys.exit(0 if c == n and ok == 'ok' else 2)
    except sqlite3.Error:
        pass
    time.sleep(1)
sys.exit(f'not activated with {n} records within {limit:.0f}s')
EOF
}
# Taps a button of the system prompt through the Simulator's accessibility
# tree. Prints "true" when a matching button was clicked.
tap() { # <exact button name>
  osascript - "$1" <<'EOF' 2>>"$out/ax-errors.txt" || echo false
on run argv
  set wanted to item 1 of argv
  tell application "Simulator" to activate
  delay 1
  tell application "System Events" to tell process "Simulator"
    repeat with e in (entire contents of window 1)
      try
        if role of e is "AXButton" then
          if (name of e is wanted) or (description of e is wanted) then
            click e
            return "true"
          end if
        end if
      end try
    end repeat
  end tell
  return "false"
end run
EOF
}
ax_dump() {
  osascript -e 'tell application "System Events" to tell process "Simulator" to get {role, name, description} of entire contents of window 1' \
    > "$out/$1.txt" 2>&1 || true
}

# S1 — clean install, prompt left unanswered.
xcrun simctl install "$udid" "$app"
log "S1 clean install, prompt unanswered"
pid1=$(launch launch-s1)
sleep 25
shot s1-clean-unanswered
ax_dump ax-s1
hive=$(hive_dir) || { fail "S1 no settings.hive"; exit 1; }
xcrun simctl spawn "$udid" launchctl list | grep -q "$bundle" \
  || fail "S1 process not running"
stop

# S2 — 1K migration with the prompt still unanswered (the D-6 gate).
log "S2 seed 1000, relaunch, prompt still unanswered"
seed "$hive" 1000
pid2=$(launch launch-s2)
if db_ready "$hive" 1000 180 | tee -a "$out/steps.txt"; then
  log "S2 pass"
else
  fail "S2 database not activated with 1000 records (prompt unanswered)"
fi
shot s2-migrated-1000-unanswered

# S3 — accept the prompt.
log "S3 tap Allow"
r=$(tap "Allow"); log "S3 tapped=$r"
sleep 3; shot s3-after-allow
echo "$r" > "$out/s3-tapped.txt"

# S4 — close and reopen: no new prompt, records kept, new process.
stop
pid4=$(launch launch-s4)
sleep 15; shot s4-relaunch
db_ready "$hive" 1000 60 | tee -a "$out/steps.txt" || fail "S4 records lost after relaunch"
[ "$pid4" != "$pid2" ] || fail "S4 relaunch reused the process"

# S5 — background, then foreground: the same process resumes.
xcrun simctl launch "$udid" com.apple.Preferences >/dev/null; sleep 8
pid5=$(launch launch-s5); sleep 5; shot s5-foreground
[ "$pid5" = "$pid4" ] || fail "S5 foreground started a new process"
stop

# S6 — fresh install, 5K migration while unanswered, then deny.
log "S6 reinstall, 5K migration, prompt unanswered"
xcrun simctl uninstall "$udid" "$bundle"
xcrun simctl install "$udid" "$app"
launch launch-s6a >/dev/null
sleep 15; shot s6-fresh-unanswered
hive=$(hive_dir) || { fail "S6 no settings.hive"; exit 1; }
stop
seed "$hive" 5000
launch launch-s6b >/dev/null
if db_ready "$hive" 5000 300 | tee -a "$out/steps.txt"; then
  log "S6 pass"
else
  fail "S6 database not activated with 5000 records (prompt unanswered)"
fi
shot s6-migrated-5000-unanswered
log "S7 tap Don't Allow"
r=$(tap "Don’t Allow"); log "S7 tapped=$r"
sleep 3; shot s7-after-deny
echo "$r" > "$out/s7-tapped.txt"
stop
launch launch-s7 >/dev/null
sleep 15; shot s7-relaunch
db_ready "$hive" 5000 60 | tee -a "$out/steps.txt" || fail "S7 records lost after relaunch"
stop

xcrun simctl spawn "$udid" log show --last 30m \
  --predicate 'process == "Runner"' --style compact \
  > "$out/runner-log.txt" 2>&1 || true
if [ -s "$out/failures.txt" ]; then
  cat "$out/failures.txt"
  exit 1
fi
log "all gates passed"
