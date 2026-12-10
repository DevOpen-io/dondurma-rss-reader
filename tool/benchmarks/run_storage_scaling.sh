#!/usr/bin/env bash
# Runs the storage scaling benchmark, one process per (variant, size) so each
# JSON's maxRss belongs to that run alone. Sequential on purpose.
# Usage: tool/benchmarks/run_storage_scaling.sh <out-dir> [sizes] [variants]
#   e.g. tool/benchmarks/run_storage_scaling.sh \
#          docs/technical-hardening/benchmarks/storage-scaling 100,1000 current,proto
set -euo pipefail
out="$(realpath -m "${1:?output directory}")"
sizes="${2:-100,1000,5000,10000,25000}"
variants="${3:-current,proto}"
cd "$(dirname "$0")/../.."
mkdir -p "$out"
for n in ${sizes//,/ }; do
  for v in ${variants//,/ }; do
    echo "== $v n=$n"
    BENCH_VARIANT="$v" BENCH_SIZES="$n" BENCH_OUT="$out/${v}_$n.json" \
      flutter test tool/benchmarks/storage_scaling_bench_test.dart \
      --reporter expanded --timeout none
  done
done
echo "wrote $out"
