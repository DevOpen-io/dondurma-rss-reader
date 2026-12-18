// Which archive a build may migrate to: an explicit
// --dart-define=DONDURMA_INDEXED_STORAGE wins on every platform (the
// rollback build passes =false); without one, the platform default applies.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/utils/platform_caps.dart';

const _defined = bool.hasEnvironment('DONDURMA_INDEXED_STORAGE');
const _value = bool.fromEnvironment('DONDURMA_INDEXED_STORAGE');

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  const nativeDefaults = {
    TargetPlatform.android: true,
    // Not before a physical-device acceptance (SQLITE-ACTIVATION-REPORT.md).
    TargetPlatform.iOS: false,
    TargetPlatform.macOS: true,
    TargetPlatform.linux: true,
    TargetPlatform.windows: true,
  };

  for (final MapEntry(key: platform, value: expected)
      in nativeDefaults.entries) {
    test('$platform: ${_defined ? 'the define wins' : 'platform default'}',
        () {
      debugDefaultTargetPlatformOverride = platform;
      expect(PlatformCaps.indexedStorageByDefault, expected);
      expect(ArticleRecordStore.indexedStorage, _defined ? _value : expected);
    });
  }

  test('an unlisted platform keeps the journal unless a define says so', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
    expect(PlatformCaps.indexedStorageByDefault, isFalse);
    expect(ArticleRecordStore.indexedStorage, _defined ? _value : isFalse);
  });
}
