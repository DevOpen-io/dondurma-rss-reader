// ISOLATED PROTOTYPE — not wired into the app, not a migration.
//
// "Body separation" for ArticleRecordStore: a metadata-only JSON index plus
// one content-addressed file per article body. The index keeps everything
// the production record keeps (ArticleRef key, owners, media manifest,
// generation, tombstone, epoch, seen, quarantine) except the body text,
// which becomes `bodyRef` (+ `bodyLength`). The index uses the production
// lock + temp-file + rename protocol (FileObservedArticlePersistence); body
// files use the same temp + flush + rename write.
//
// Deliberately missing (see ADR-001): migration of inline bodies, GC of
// unreferenced body files, legacy schema-1 input, wipeAll/journal interplay.
// The digest is 64-bit FNV-1a + length — fine for a benchmark, NOT a
// production content address (no collision resistance).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

class BodySeparatedRecordStore {
  BodySeparatedRecordStore(this.root)
    : _index = FileObservedArticlePersistence(
        stateFile: File('${root.path}/article-index.v3.json'),
      );

  static const int schemaVersion = 3;

  final Directory root;
  final FileObservedArticlePersistence _index;

  File get indexFile => _index.stateFile;
  Directory get bodyDir => Directory('${root.path}/bodies');

  /// 64-bit FNV-1a over UTF-16 code units, plus the length.
  static String digest(String body) {
    var h = 0xcbf29ce484222325;
    for (var i = 0; i < body.length; i++) {
      h ^= body.codeUnitAt(i);
      h *= 0x100000001b3;
    }
    return '${h.toUnsigned(64).toRadixString(16).padLeft(16, '0')}'
        '-${body.length}';
  }

  /// Fan-out keeps directories small: `bodies/<2 hex>/<digest>.body`.
  File bodyFile(String ref) =>
      File('${bodyDir.path}/${ref.substring(0, 2)}/$ref.body');

  /// Index JSON of [record]: the production record JSON without `body`.
  static Map<String, dynamic> metaJson(ArticleRecord record, String? bodyRef) {
    final json = record.toJson()..remove('body');
    if (bodyRef != null) {
      json['bodyRef'] = bodyRef;
      json['bodyLength'] = record.body!.length;
    }
    return json;
  }

  static Map<String, dynamic> emptyState(int epoch) => {
    'schema': schemaVersion,
    'records': <String, dynamic>{},
    'seen': <String, dynamic>{},
    'quarantine': <String, dynamic>{},
    'epoch': epoch,
  };

  // Same decode reuse as production: skip jsonDecode for byte-identical text.
  String? _decodedRaw;
  Map<String, dynamic>? _decodedState;

  Map<String, dynamic>? _decode(String raw) {
    if (raw != _decodedRaw) {
      _decodedState = _tryDecode(raw);
      _decodedRaw = raw;
    }
    final state = _decodedState;
    return state == null ? null : _copyState(state);
  }

  static Map<String, dynamic>? _tryDecode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['schema'] != schemaVersion) return null;
      Map<String, dynamic> map(String key) => decoded[key] is Map
          ? Map<String, dynamic>.from(decoded[key] as Map)
          : <String, dynamic>{};
      return {
        'schema': schemaVersion,
        'records': map('records'),
        'seen': map('seen'),
        'quarantine': map('quarantine'),
        'epoch': decoded['epoch'] is int ? decoded['epoch'] as int : 0,
      };
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _copyState(Map<String, dynamic> state) => {
    ...state,
    for (final key in const ['records', 'seen', 'quarantine'])
      key: Map<String, dynamic>.of(state[key] as Map<String, dynamic>),
  };

  Future<Map<String, dynamic>?> _readState() async {
    final raw = await _index.read();
    if (raw == null || raw.isEmpty) return emptyState(0);
    return _decode(raw);
  }

  Future<void> _writeState(Map<String, dynamic> state) async {
    final raw = jsonEncode(state);
    await _index.write(raw);
    _decodedRaw = raw;
    _decodedState = _copyState(state);
  }

  /// Body text of [ref]; null when the file is missing — the caller must
  /// then treat the body as not ready, never as empty.
  Future<String?> _readBody(String? ref) async {
    if (ref == null) return null;
    try {
      return await bodyFile(ref).readAsString();
    } on FileSystemException {
      return null;
    }
  }

  /// Writes the body before the index that references it; an existing file
  /// with the same digest is reused (content addressing).
  Future<String> _putBody(String body) async {
    final ref = digest(body);
    final file = bodyFile(ref);
    if (await file.exists()) return ref;
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}'
      '-${Random().nextInt(1 << 32)}',
    );
    try {
      await temp.writeAsString(body, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    return ref;
  }

  static ArticleRecord? _decodeMeta(Map<String, dynamic> state, String key) {
    final raw = state['records'][key];
    if (raw is! Map) return null;
    try {
      return ArticleRecord.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  Future<ArticleRecord?> _withBody(
    Map<String, dynamic> state,
    String key,
  ) async {
    final meta = _decodeMeta(state, key);
    if (meta == null) return null;
    final ref = (state['records'][key] as Map)['bodyRef'] as String?;
    if (ref == null) return meta;
    final body = await _readBody(ref);
    return body == null
        ? meta.copyWith(body: () => null, bodyState: MediaState.pending)
        : meta.copyWith(body: () => body);
  }

  /// Full record including its body (one index access + one body file).
  Future<ArticleRecord?> read(ArticleRef ref) async {
    final state = await _readState();
    return state == null ? null : _withBody(state, ref.key);
  }

  /// Metadata only — bodies stay on disk (`body` is null).
  Future<List<ArticleRecord>> listMetadata() async {
    final state = await _readState();
    if (state == null) return const [];
    return [
      for (final key in (state['records'] as Map).keys)
        ?_decodeMeta(state, key as String),
    ];
  }

  /// Every record with its body: one file read per record with a body.
  Future<List<ArticleRecord>> listRecords() async {
    final state = await _readState();
    if (state == null) return const [];
    final result = <ArticleRecord>[];
    for (final key in (state['records'] as Map).keys) {
      final record = await _withBody(state, key as String);
      if (record != null) result.add(record);
    }
    return result;
  }

  /// Same contract as [ArticleRecordStore.mutate]; the update sees the full
  /// record (body loaded), and the body file is only written when its
  /// digest changes.
  Future<StoreWriteResult> mutate(
    ArticleRef ref,
    ArticleRecord? Function(ArticleRecord? current) update, {
    int? expectedEpoch,
  }) => mutateMany([ref], (_, c) => update(c), expectedEpoch: expectedEpoch);

  Future<StoreWriteResult> mutateMany(
    Iterable<ArticleRef> refs,
    ArticleRecord? Function(ArticleRef ref, ArticleRecord? current) update, {
    int? expectedEpoch,
  }) async {
    try {
      final result = await _index.runExclusive(() async {
        final state = await _readState();
        if (state == null) return StoreWriteResult.failed;
        if (expectedEpoch != null && state['epoch'] != expectedEpoch) {
          return StoreWriteResult.rejected;
        }
        final records = state['records'] as Map<String, dynamic>;
        var changed = false;
        for (final ref in refs) {
          if (ref.id.isEmpty) continue;
          final current = await _withBody(state, ref.key);
          final next = update(ref, current);
          if (identical(next, current)) continue;
          changed = true;
          if (next == null) {
            records.remove(ref.key);
            continue;
          }
          final coerced = next.copyWith(id: ref.id, feedUrl: ref.feedUrl);
          final body = coerced.body;
          final bodyRef = body == null ? null : await _putBody(body);
          records[ref.key] = metaJson(coerced, bodyRef);
        }
        if (changed) await _writeState(state);
        return StoreWriteResult.applied;
      });
      return result.acquired ? result.value! : StoreWriteResult.failed;
    } catch (_) {
      return StoreWriteResult.failed;
    }
  }
}
