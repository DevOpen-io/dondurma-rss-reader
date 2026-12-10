#!/usr/bin/env bash
# Real process termination during the indexed-archive migration. Each
# round: seed a v3 archive, run the migration and SIGKILL the process
# after a random 0-1500 ms, then verify that the next start finishes it
# exactly (contents equal, no source or temporary left).
# Usage: tool/crash/run_migration_kill_loop.sh <rounds> <out-file>
set -u
rounds=${1:-20}
out=${2:-/dev/stdout}
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
pass=0
for round in $(seq 1 "$rounds"); do
  dir="$root/.dart_tool/crash_migration/$round"
  rm -rf "$dir" && mkdir -p "$dir"
  MIGRATE_DIR="$dir" MIGRATE_MODE=seed flutter test tool/crash/migration_kill_child_test.dart > /dev/null 2>&1
  ms=$((RANDOM % 1500))
  MIGRATE_DIR="$dir" MIGRATE_MODE=kill MIGRATE_KILL_MS=$ms flutter test tool/crash/migration_kill_child_test.dart > /dev/null 2>&1
  state=$( [ -f "$dir/feeds.hive.article-archive.db" ] && echo active || ( [ -f "$dir/feeds.hive.article-archive.db.migrating" ] && echo building || echo not-started ) )
  result=$(MIGRATE_DIR="$dir" MIGRATE_MODE=verify flutter test tool/crash/migration_kill_child_test.dart 2>&1 | grep -o 'MIGRATE_VERIFY.*' | head -1)
  echo "round $round: killed at ${ms} ms ($state); $result" >> "$out"
  case "$result" in "MIGRATE_VERIFY ok"*) pass=$((pass+1));; esac
  rm -rf "$dir"
done
echo "passed $pass/$rounds" >> "$out"
