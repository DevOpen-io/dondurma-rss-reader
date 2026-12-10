// Lower bound for one crash-safe record mutation on this machine.
//
// Run: dart run tool/benchmarks/floor/durable_write_floor.dart <dir on the
// real disk, not tmpfs> [out.json]
//
// Any storage design that survives a crash mid-write and never exposes a
// torn record must at least: write the changed bytes to a new file, flush
// them to stable storage (fsync), and atomically rename the file into place.
// This program measures exactly that sequence for the byte sizes one record
// mutation has to persist, so no design can be faster on this disk. (A
// design that skips fsync is faster only by giving up durability.)
import 'dart:convert';
import 'dart:io';
import 'dart:math';

Future<void> main(List<String> args) async {
  final dir = Directory(args.first)..createSync(recursive: true);
  final out = args.length > 1 ? args[1] : null;
  final rnd = Random(42);
  final results = <Map<String, Object?>>[];

  Future<void> measure(String name, int bytes, {required bool fsync}) async {
    final payload = List<int>.generate(bytes, (_) => 32 + rnd.nextInt(90));
    final target = File('${dir.path}/$name.bin');
    final samples = <int>[];
    for (var i = 0; i < 3 + 30; i++) {
      final sw = Stopwatch()..start();
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsBytes(payload, flush: fsync);
      await tmp.rename(target.path);
      if (i >= 3) samples.add(sw.elapsedMicroseconds);
    }
    samples.sort();
    int p(double q) =>
        samples[((q * samples.length).ceil() - 1).clamp(0, samples.length - 1)];
    results.add({
      'name': name,
      'bytes': bytes,
      'fsync': fsync,
      'samples_us': samples,
      'median_us': p(0.5),
      'p95_us': p(0.95),
    });
    stdout.writeln(
      '$name bytes=$bytes fsync=$fsync median=${p(0.5) / 1000} ms '
      'p95=${p(0.95) / 1000} ms',
    );
  }

  // One article body (median realistic size) — what a body mutation must
  // persist at minimum.
  await measure('body_16k_durable', 16 * 1024, fsync: true);
  // One metadata/index entry — what an owner/state mutation must persist.
  await measure('meta_660b_durable', 660, fsync: true);
  // The same without fsync: the cost of the bytes alone (not crash-safe).
  await measure('body_16k_no_fsync', 16 * 1024, fsync: false);
  // The whole current state file at 1,000 realistic records (~21 MB),
  // durably — what the current store writes per mutation.
  await measure('state_21mb_durable', 21 * 1024 * 1024, fsync: true);

  if (out != null) {
    File(out).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'dir': 'real disk (path omitted)',
        'os': Platform.operatingSystemVersion,
        'results': results,
      }),
    );
  }
  dir.deleteSync(recursive: true);
}
