// CI only (sqlite-verify.yml): writes one saved bookmark into a fresh
// Hive directory, so the app's start-up re-registration of saved
// bookmarks touches the article archive — and, in a SQLite build, creates
// and activates its database.
//
//   dart run tool/ci/seed_bookmark.dart <hive directory>
import 'dart:convert';

import 'package:hive_ce/hive.dart';

Future<void> main(List<String> args) async {
  Hive.init(args.single);
  final box = await Hive.openBox('bookmarks');
  await box.put(
    'bookmarkedItemsJson',
    jsonEncode([
      {
        'id': 'ci-1',
        'siteName': 'CI',
        'title': 'CI bookmark',
        'description': 'Seeded by sqlite-verify.yml',
        'link': 'https://example.invalid/ci-1',
        'feedUrl': 'https://example.invalid/feed',
        'isBookmarked': true,
      },
    ]),
  );
  await box.put('bookmarkedItemIds', ['ci-1']);
  await box.close();
}
