import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:ice_cream_rss_reader/services/feed_fetch_metadata.dart';

/// HTTP fetch metadata shared by the foreground refresher and the
/// background isolate: both read the same `feeds` keys, so both must
/// decode them the same way and survive corrupt values.
void main() {
  late Box box;
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('fetch_meta');
    Hive.init(dir.path);
    box = await Hive.openBox('feeds');
  });

  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  test('validators and redirects round-trip under the legacy keys', () async {
    await FeedFetchMetadata.saveValidators(box, {
      'https://a.test/rss': {'etag': '"x"', 'lastModified': null},
    });
    await FeedFetchMetadata.saveRedirects(box, {
      'https://a.test/rss': 'https://b.test/rss',
    });

    // Stored exactly as before, so older builds and backups still read it.
    expect(jsonDecode(box.get('feedValidators') as String), {
      'https://a.test/rss': {'etag': '"x"', 'lastModified': null},
    });
    expect(jsonDecode(box.get('feedRedirects') as String), {
      'https://a.test/rss': 'https://b.test/rss',
    });
    expect(FeedFetchMetadata.loadValidators(box), {
      'https://a.test/rss': {'etag': '"x"', 'lastModified': null},
    });
    expect(FeedFetchMetadata.loadRedirects(box), {
      'https://a.test/rss': 'https://b.test/rss',
    });
  });

  test('absent, corrupt or wrongly typed values read as empty', () async {
    expect(FeedFetchMetadata.loadValidators(box), isEmpty);
    expect(FeedFetchMetadata.loadRedirects(box), isEmpty);

    await box.put('feedValidators', '{not json');
    await box.put('feedRedirects', '[1, 2]');
    expect(FeedFetchMetadata.loadValidators(box), isEmpty);
    expect(FeedFetchMetadata.loadRedirects(box), isEmpty);

    await box.put('feedValidators', 42);
    await box.put('feedRedirects', '');
    expect(FeedFetchMetadata.loadValidators(box), isEmpty);
    expect(FeedFetchMetadata.loadRedirects(box), isEmpty);
  });

  test('redirect values are coerced to strings', () async {
    await box.put('feedRedirects', jsonEncode({'https://a.test/rss': 7}));
    expect(FeedFetchMetadata.loadRedirects(box), {'https://a.test/rss': '7'});
  });
}
