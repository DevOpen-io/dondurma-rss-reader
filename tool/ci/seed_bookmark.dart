// CI only (sqlite-verify.yml, desktop-build.yml runtime acceptance):
// writes saved bookmarks into a fresh Hive directory, so the app's start-up
// re-registration of saved bookmarks touches the article archive — and, in
// a SQLite build, creates and activates its database. With a count, writes
// that many deterministic bookmarks with Turkish, Spanish and English text
// (about 2 KB each), for the release-binary migration check.
//
//   dart run tool/ci/seed_bookmark.dart <hive directory> [count]
import 'dart:convert';

import 'package:hive_ce/hive.dart';

const _words = [
  'İstanbul', 'ılık', 'çevrimdışı', 'şehir', 'güneş', 'información', //
  'niño', 'río', 'reader', 'offline', 'privacy', 'river',
];

Future<void> main(List<String> args) async {
  Hive.init(args.first);
  final count = args.length > 1 ? int.parse(args[1]) : 1;
  final items = count == 1
      ? [
          {
            'id': 'ci-1',
            'siteName': 'CI',
            'title': 'CI bookmark',
            'description': 'Seeded by sqlite-verify.yml',
            'link': 'https://example.invalid/ci-1',
            'feedUrl': 'https://example.invalid/feed',
            'isBookmarked': true,
          },
        ]
      : [
          for (var i = 0; i < count; i++)
            {
              'id': 'ci-$i',
              'siteName': 'CI ${i % 7}',
              'title': 'Article $i: ${_text(i, 6)}',
              'description': _text(i * 31 + 7, 280),
              'link': 'https://example.invalid/${i % 7}/$i',
              'feedUrl': 'https://example.invalid/feed/${i % 7}',
              'isBookmarked': true,
            },
        ];
  final box = await Hive.openBox('bookmarks');
  await box.put('bookmarkedItemsJson', jsonEncode(items));
  await box.put('bookmarkedItemIds', [for (final i in items) i['id']]);
  await box.close();
}

String _text(int seed, int n) => [
  for (var k = 0; k < n; k++) _words[(seed * 7 + k * 13) % _words.length],
].join(' ');
