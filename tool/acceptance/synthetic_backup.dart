// A deterministic synthetic dataset for release acceptance builds: an app
// backup (Settings → Restore) of N bookmarks with their article bodies.
// Restoring it in a release build gives every bookmark a durable archive
// record, RSS body ready, with no network request (full text off, no
// images, no subscriptions). Same N → byte-identical file.
//
//   dart run tool/acceptance/synthetic_backup.dart <count> <out.json>
//
// See docs/technical-hardening/REAL-DEVICE-TEST-CHECKLIST.md.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _words = [
  'reader', 'offline', 'article', 'privacy', 'river', 'mountain', //
  'haber', 'şehir', 'güneş', 'yağmur', 'öğrenci', 'kütüphane',
];

/// The backup document for [count] bookmarks.
String syntheticBackup(int count) {
  final rnd = Random(7);
  String text(int n) =>
      [for (var i = 0; i < n; i++) _words[rnd.nextInt(_words.length)]].join(' ');
  final start = DateTime.utc(2026, 1, 1);
  return const JsonEncoder.withIndent(' ').convert({
    'format': 'dondurma-backup',
    'version': 1,
    'createdAt': '2026-12-12T00:00:00.000Z',
    'settings': {
      'autoFullText': false,
      'syncBackground': false,
      'notificationsEnabled': false,
    },
    'bookmarks': [
      for (var i = 0; i < count; i++)
        {
          'id': 'acceptance-$i',
          'siteName': 'Acceptance ${i % 5}',
          'title': 'Article $i: ${text(6)}',
          'description': text(30),
          'isBookmarked': true,
          'isRead': false,
          'link': 'https://acceptance.invalid/${i % 5}/$i',
          'imageUrl': null,
          // About 4 KB of text, no images: nothing to download.
          'content': [for (var p = 0; p < 6; p++) '<p>${text(80)}</p>'].join(),
          'pubDate': start.add(Duration(hours: i)).toIso8601String(),
          'category': 'Acceptance',
          'feedUrl': 'https://acceptance.invalid/feed${i % 5}.xml',
          'tags': <String>[],
        },
    ],
    'readItems': <Object>[],
  });
}

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('usage: synthetic_backup.dart <count> <out.json>');
    exit(64);
  }
  File(args[1]).writeAsStringSync(syntheticBackup(int.parse(args[0])));
}
