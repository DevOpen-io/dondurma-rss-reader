#!/usr/bin/env bash
# Runs the host benchmarks and writes raw results to $1 (JSON).
# Usage: tool/benchmarks/run.sh docs/technical-hardening/benchmarks/final.json
set -euo pipefail
out="$(realpath -m "${1:?output json path}")"
cd "$(dirname "$0")/../.."
BENCH_OUT="$out" flutter test tool/benchmarks/core_bench_test.dart \
  --reporter expanded --timeout none
echo "wrote $out"
