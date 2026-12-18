#!/usr/bin/env bash
# Real process termination of an archive writer (Phase 4 A.3/N). Each round:
# start the writer, SIGKILL its Dart process (flutter_tester) at a random
# moment, then verify that every acknowledged write survived and the
# archive opens. Usage: tool/crash/run_kill_loop.sh <rounds> <out-file>
# Uses .dart_tool/crash (disk-backed, gitignored). Synthetic data only.
# CRASH_BACKEND=sqlite runs the same loop on the indexed archive.
set -u
rounds=${1:-20}
out=${2:-/dev/stdout}
root=$(cd "$(dirname "$0")/../.." && pwd)
work="$root/.dart_tool/crash"
rm -rf "$work" && mkdir -p "$work/archive"
cd "$root"
# Compile once: later runs reuse the cached build.
start=0
pass=0
for round in $(seq 1 "$rounds"); do
  acks="$work/acks_$round.txt"
  : > "$acks"
  CRASH_DIR="$work/archive" CRASH_START=$start CRASH_ACKS="$acks" \
    flutter test tool/crash/crash_writer_test.dart > "$work/writer_$round.log" 2>&1 &
  driver=$!
  # Wait for the first acknowledgement, then a random 0.2-2.5 s more.
  for _ in $(seq 1 600); do grep -q '^ACK ' "$acks" && break; sleep 0.1; done
  sleep "$(awk -v s=$RANDOM 'BEGIN{srand(s); printf "%.2f", 0.2+rand()*2.3}')"
  # The flutter_tester child of this driver is the process holding the
  # archive's files and locks: kill exactly that one.
  tester=$(pgrep -P "$driver" -f flutter_tester || true)
  for child in $(pgrep -P "$driver"); do
    t=$(pgrep -P "$child" -f flutter_tester || true)
    [ -n "$t" ] && tester="$tester $t"
  done
  if [ -z "${tester// }" ]; then
    echo "round $round: no flutter_tester found" >> "$out"
    kill "$driver" 2>/dev/null; wait "$driver" 2>/dev/null; continue
  fi
  kill -9 $tester
  kill "$driver" 2>/dev/null; wait "$driver" 2>/dev/null
  count=$(grep -c '^ACK ' "$acks")
  # Every write acknowledged in any round so far must still be there.
  cat "$work"/acks_*.txt > "$work/all_acks.txt"
  result=$(CRASH_DIR="$work/archive" CRASH_ACKS="$work/all_acks.txt" \
    flutter test tool/crash/crash_verify_test.dart --reporter=expanded 2>&1 | grep -o 'VERIFY.*' | head -1)
  echo "round $round: killed after $count acks; $result" >> "$out"
  case "$result" in "VERIFY ok"*) pass=$((pass+1));; esac
  start=$((start+100000))
done
echo "passed $pass/$rounds" >> "$out"
