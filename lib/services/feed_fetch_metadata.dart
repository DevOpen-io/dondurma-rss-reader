import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';

/// Per-feed HTTP fetch metadata kept in the `feeds` box, read and written by
/// both the foreground refresher and the background isolate.
///
/// - `feedValidators`: `{ feedUrl: {etag, lastModified} }` for conditional
///   requests. A missing validator only makes the next fetch unconditional.
/// - `feedRedirects`: `{ canonicalUrl: resolvedUrl }` learned from permanent
///   redirects, so a moved feed is fetched at its new location directly.
///
/// Values are JSON strings; absent or corrupt values read as empty.
abstract final class FeedFetchMetadata {
  static const validatorsKey = 'feedValidators';
  static const redirectsKey = 'feedRedirects';

  static Map<String, dynamic> loadValidators(Box box) {
    final decoded = _decodeMap(box.get(validatorsKey));
    return decoded == null ? {} : decoded.cast<String, dynamic>();
  }

  static Future<void> saveValidators(
    Box box,
    Map<String, dynamic> validators,
  ) => box.put(validatorsKey, jsonEncode(validators));

  static Map<String, String> loadRedirects(Box box) {
    final decoded = _decodeMap(box.get(redirectsKey));
    if (decoded == null) return {};
    return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
  }

  static Future<void> saveRedirects(Box box, Map<String, String> redirects) =>
      box.put(redirectsKey, jsonEncode(redirects));

  static Map<dynamic, dynamic>? _decodeMap(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
