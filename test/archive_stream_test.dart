import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/archive_stream.dart';

/// Phase 4 G: the bounded-memory snapshot scanner reads exactly what a full
/// jsonDecode reads.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('archive_stream_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String nasty(Random rnd) {
    const pieces = [
      '{',
      '}',
      '[',
      ']',
      '"',
      r'\',
      ',',
      ':',
      'ç',
      'ğ',
      'İ',
      'ı',
      '😀',
      'ñ',
      '\n',
      '\t',
      r'\u0000',
      'plain',
      ' ',
      '{"a":1}',
    ];
    return [
      for (var i = rnd.nextInt(12); i > 0; i--)
        pieces[rnd.nextInt(pieces.length)],
    ].join();
  }

  test('random archives scan the same as a full decode, across chunk '
      'boundaries', () {
    final rnd = Random(4);
    for (var run = 0; run < 60; run++) {
      final state = {
        'schema': 2,
        'records': {
          for (var i = rnd.nextInt(30); i > 0; i--)
            jsonEncode([
              'https://f${rnd.nextInt(3)}.test/${nasty(rnd)}',
              'id$i',
            ]): {
              'id': 'id$i',
              'title': nasty(rnd),
              'body': nasty(rnd) * rnd.nextInt(50),
              'owners': ['bookmark'],
              'media': {
                nasty(rnd): {'byteSize': rnd.nextInt(9)},
              },
              'generation': rnd.nextInt(5),
              'tombstoned': rnd.nextBool(),
              'nextRetryAt': null,
              'score': rnd.nextDouble(),
            },
        },
        'seen': {
          for (var i = rnd.nextInt(5); i > 0; i--)
            'k$i${nasty(rnd)}': '2026-01-0${1 + i}',
        },
        'quarantine': <String, dynamic>{},
        'epoch': rnd.nextInt(1 << 30),
      };
      final file = File('${dir.path}/s$run.json')
        ..writeAsStringSync(
          run.isEven ? encodeArchiveSnapshot(state, run) : jsonEncode(state),
        );
      final got = <String, Map<String, Object?>>{
        'records': {},
        'seen': {},
        'quarantine': {},
      };
      final scanner = ArchiveSnapshotScanner(file, chunkSize: 1 + run % 13);
      scanner.scan((map, key, raw) => got[map]![key] = jsonDecode(raw));
      final expected = jsonDecode(file.readAsStringSync()) as Map;
      expect(got['records'], expected['records'], reason: 'run $run');
      expect(got['seen'], expected['seen']);
      expect(got['quarantine'], expected['quarantine']);
      expect(scanner.scalars['epoch'], expected['epoch']);
      expect(scanner.scalars['schema'], 2);
      if (run.isEven) expect(scanner.scalars['gen'], run);
    }
  });

  test('a truncated or trailing-garbage snapshot is refused', () {
    final file = File('${dir.path}/bad.json');
    for (final text in [
      '{"schema":2,"records":{"a":{"x":1}',
      '{"schema":2,"records":{}}x',
      '[1,2]',
      '{"schema":2,"records":{"a":}}',
    ]) {
      file.writeAsStringSync(text);
      expect(
        () => ArchiveSnapshotScanner(file).scan((_, _, _) {}),
        throwsFormatException,
        reason: text,
      );
    }
  });
}
