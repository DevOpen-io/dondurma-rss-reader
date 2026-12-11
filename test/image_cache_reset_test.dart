import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/image_cache_service.dart';

/// Phase 5 C: a factory reset empties the app's own image caches.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'clearImageCaches removes cached thumbnails and article images',
    () async {
      final temp = Directory.systemTemp.createTempSync('image_cache_reset_');
      addTearDown(() => temp.deleteSync(recursive: true));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => temp.path,
          );
      final bytes = Uint8List.fromList(List.filled(256, 7));
      await ThumbnailCacheManager.instance.putFile(
        'https://img.test/thumb.png',
        bytes,
      );
      await ArticleCacheManager.instance.putFile(
        'https://img.test/article.png',
        bytes,
      );
      Iterable<File> cached(String dir) {
        final d = Directory('${temp.path}/$dir');
        // The cache's own index (a Hive box) stays, logically emptied — the
        // lookup below proves the record is gone.
        return d.existsSync()
            ? d
                  .listSync(recursive: true)
                  .whereType<File>()
                  .where((f) => !f.path.contains('/hive/'))
            : const [];
      }

      expect(cached('thumb_cache'), isNotEmpty);
      expect(cached('article_cache'), isNotEmpty);

      await clearImageCaches();

      expect(cached('thumb_cache'), isEmpty);
      expect(cached('article_cache'), isEmpty);
      expect(
        await ThumbnailCacheManager.instance.getFileFromCache(
          'https://img.test/thumb.png',
        ),
        isNull,
      );
    },
  );
}
