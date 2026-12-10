// Phase 4 I: SQLite FTS5 as a FUTURE search capability — evaluation only.
// Nothing here is wired into the app; current search stays the in-memory
// case-insensitive substring match of feed_list_filter.dart (title,
// description, site name).
//
//   BENCH_SIZES=10000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase4_fts5_eval_test.dart
//
// Measured per size, host JIT, synthetic TR / ES / EN data:
// - reference: the current Dart substring scan over in-memory metadata.
// - like: SQLite `LIKE '%q%'` over the metadata table (SQLite folds only
//   ASCII case — parity is checked, not assumed).
// - fts5_trigram: FTS5 `tokenize='trigram'` (substring capable, queries of
//   3+ characters; shorter ones must fall back to a scan).
// - fts5_unicode61: FTS5 word tokenizer (token search — NOT the current
//   semantics; measured to show the difference).
// For each engine: result parity with the reference per query, latency of
// title / description / body search, source / bookmark / date filters and
// a combined query, index size, build and per-update cost.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

final _env = Platform.environment;

const _tr = [
  'İstanbul',
  'Ankara',
  'ekonomi',
  'şirket',
  'güncelleme',
  'öğrenci',
  'çalışma',
  'Işık',
  'ılık',
  'yazılım',
  'haber',
  'dünya',
  'seçim',
  'üniversite',
  'göç',
  'Çanakkale',
  'ŞEHİR',
  'iğne',
];
const _es = [
  'España',
  'economía',
  'año',
  'niño',
  'canción',
  'educación',
  'público',
  'investigación',
  'mañana',
  'Córdoba',
  'política',
  'información',
];
const _en = [
  'market',
  'software',
  'update',
  'election',
  'climate',
  'research',
  'Science',
  'energy',
  'policy',
  'Startup',
  'security',
  'release',
];

class _Doc {
  _Doc(
    this.i,
    this.title,
    this.description,
    this.site,
    this.body,
    this.feed,
    this.bookmarked,
    this.published,
  );
  final int i;
  final String title, description, site, body, feed;
  final bool bookmarked;
  final int published;
}

String _words(Random r, List<String> pool, int n) => List.generate(
  n,
  (_) =>
      '${pool[r.nextInt(pool.length)]}${r.nextInt(4) == 0 ? r.nextInt(99) : ''}',
).join(' ');

_Doc _doc(int i) {
  final r = Random(i * 7919 + 11);
  final pool = switch (i % 3) {
    0 => _tr,
    1 => _es,
    _ => _en,
  };
  final body = StringBuffer('<p>');
  while (body.length < 1500 + r.nextInt(4000)) {
    body.write('${_words(r, pool, 12)}. ');
  }
  return _Doc(
    i,
    _words(r, pool, 7),
    _words(r, pool, 25),
    'Site ${i % 200}',
    '${body.toString()}</p>',
    'https://feed${i % 200}.example/rss',
    i % 5 == 0,
    1767225600 + i * 60,
  );
}

/// The app's current semantics (feed_list_filter.dart).
bool _reference(_Doc d, String q) {
  final query = q.toLowerCase();
  return d.title.toLowerCase().contains(query) ||
      d.description.toLowerCase().contains(query) ||
      d.site.toLowerCase().contains(query);
}

/// Title, description and site folded as the app folds them; a separator
/// no query can span (queries are single-field substrings in the app).
String _folded(_Doc d) =>
    '${d.title.toLowerCase()}\u0001${d.description.toLowerCase()}'
    '\u0001${d.site.toLowerCase()}';

int _us(void Function() f) {
  final sw = Stopwatch()..start();
  f();
  return sw.elapsedMicroseconds;
}

int _median(List<int> v) => (v..sort())[v.length ~/ 2];

String _ftsQuote(String q) => '"${q.replaceAll('"', '""')}"';

void main() {
  final sizes = (_env['BENCH_SIZES'] ?? '1000')
      .split(',')
      .map(int.parse)
      .toList();
  final out = <String, Object?>{
    'sqlite_version': sqlite3.version.libVersion,
    'host': '${Platform.operatingSystem} ${Platform.numberOfProcessors} cpu',
    'mode': 'flutter test (host JIT)',
  };

  // Queries: multilingual, mixed case, diacritics, a 2-character query
  // (below the trigram minimum) and ones that exist only in bodies.
  const queries = [
    'istanbul',
    'İSTANBUL',
    'şirket',
    'ŞİRKET',
    'ışık',
    'IŞIK',
    'Çanak',
    'economía',
    'ECONOMÍA',
    'niño',
    'año',
    'market',
    'SCIENCE',
    'site 17',
    'ek',
    'zzzz',
  ];

  test('fts5 evaluation', () {
    for (final n in sizes) {
      // On disk, not /tmp (tmpfs here: fsync would cost nothing).
      final dir = (Directory(
        '.dart_tool/fts5_bench',
      )..createSync(recursive: true)).createTempSync('fts5-eval-');
      final row = <String, Object?>{};
      try {
        final docs = [for (var i = 0; i < n; i++) _doc(i)];
        final db = sqlite3.open('${dir.path}/a.db')
          ..execute('PRAGMA journal_mode=WAL')
          ..execute('PRAGMA synchronous=FULL')
          ..execute('''
            CREATE TABLE records(rowid INTEGER PRIMARY KEY, title TEXT,
              description TEXT, site TEXT, feed TEXT, bookmarked INTEGER,
              published INTEGER);
            CREATE TABLE bodies(rowid INTEGER PRIMARY KEY, body TEXT);
            CREATE INDEX records_feed ON records(feed, published);
            CREATE INDEX records_published ON records(published);
          ''');
        db.execute('BEGIN');
        final ins = db.prepare('INSERT INTO records VALUES(?,?,?,?,?,?,?)');
        final insB = db.prepare('INSERT INTO bodies VALUES(?,?)');
        for (final d in docs) {
          ins.execute([
            d.i,
            d.title,
            d.description,
            d.site,
            d.feed,
            d.bookmarked ? 1 : 0,
            d.published,
          ]);
          insB.execute([d.i, d.body]);
        }
        db.execute('COMMIT');
        ins.close();
        insB.close();
        int pages() => db.select('PRAGMA page_count').first.values.first as int;
        final baseBytes = pages() * 4096;
        row['base_db_bytes'] = baseBytes;

        // Indexes: external-content FTS5 tables over the same rows.
        for (final (name, tok) in [
          ('meta_tri', 'trigram'),
          ('meta_word', 'unicode61 remove_diacritics 0'),
        ]) {
          row['${name}_build_us'] = _us(() {
            db.execute(
              "CREATE VIRTUAL TABLE $name USING fts5(title, description, site, "
              "content='records', content_rowid='rowid', tokenize='$tok')",
            );
            db.execute("INSERT INTO $name($name) VALUES('rebuild')");
          });
        }
        // Parity candidate: the app folds case in Dart (String.toLowerCase);
        // SQLite folds differently (LIKE: ASCII only; FTS5: no Turkish
        // dotted/dotless I). So index text folded by Dart and fold the query
        // the same way: substring semantics then come from trigram matching.
        row['meta_tri_folded_build_us'] = _us(() {
          db.execute(
            "CREATE VIRTUAL TABLE meta_fold USING fts5(text, "
            "tokenize='trigram case_sensitive 1')",
          );
          db.execute('BEGIN');
          final st = db.prepare(
            'INSERT INTO meta_fold(rowid, text) VALUES(?,?)',
          );
          for (final d in docs) {
            st.execute([d.i, _folded(d)]);
          }
          st.close();
          db.execute('COMMIT');
        });
        final beforeBody = pages() * 4096;
        row['body_tri_build_us'] = _us(() {
          db.execute(
            "CREATE VIRTUAL TABLE body_tri USING fts5(body, "
            "content='bodies', content_rowid='rowid', tokenize='trigram')",
          );
          db.execute("INSERT INTO body_tri(body_tri) VALUES('rebuild')");
        });
        final afterBody = pages() * 4096;
        row['meta_indexes_bytes'] = beforeBody - baseBytes;
        row['body_trigram_index_bytes'] = afterBody - beforeBody;

        // Parity with the current semantics, per query.
        final parity = <String, Object?>{};
        for (final q in queries) {
          final want = {
            for (final d in docs)
              if (_reference(d, q)) d.i,
          };
          Set<int> ids(String sql, List<Object?> args) => {
            for (final r in db.select(sql, args)) r.values.first as int,
          };
          final like = ids(
            "SELECT rowid FROM records WHERE title LIKE ?1 OR description "
            "LIKE ?1 OR site LIKE ?1",
            ['%$q%'],
          );
          Set<int>? tri;
          if (q.runes.length >= 3) {
            tri = ids('SELECT rowid FROM meta_tri WHERE meta_tri MATCH ?', [
              _ftsQuote(q),
            ]);
          }
          Set<int>? folded;
          if (q.toLowerCase().runes.length >= 3) {
            folded = ids(
              'SELECT rowid FROM meta_fold WHERE meta_fold MATCH ?',
              [_ftsQuote(q.toLowerCase())],
            );
          }
          final word = ids(
            'SELECT rowid FROM meta_word WHERE meta_word MATCH ?',
            [_ftsQuote(q)],
          );
          parity[q] = {
            'reference': want.length,
            'like_equal': like.length == want.length && like.containsAll(want),
            'like': like.length,
            'trigram_equal': tri == null
                ? 'n/a (<3 chars: scan fallback)'
                : tri.length == want.length && tri.containsAll(want),
            'trigram': tri?.length,
            'folded_trigram_equal': folded == null
                ? 'n/a (<3 chars: scan fallback)'
                : folded.length == want.length && folded.containsAll(want),
            'word_equal': word.length == want.length && word.containsAll(want),
            'word': word.length,
          };
        }
        row['parity'] = parity;

        // Latency (median of 15 runs each).
        Map<String, int> time(Map<String, void Function()> ops) => {
          for (final e in ops.entries)
            e.key: _median([for (var k = 0; k < 15; k++) _us(e.value)]),
        };
        const q = 'ekonomi';
        row['latency_median_us'] = time({
          'dart_substring_scan': () =>
              docs.where((d) => _reference(d, q)).length,
          'dart_substring_scan_bodies': () =>
              docs.where((d) => d.body.toLowerCase().contains(q)).length,
          'sqlite_like_meta': () => db.select(
            "SELECT rowid FROM records WHERE title LIKE ?1 OR description "
            "LIKE ?1 OR site LIKE ?1",
            ['%$q%'],
          ),
          'fts5_trigram_title': () => db.select(
            'SELECT rowid FROM meta_tri WHERE meta_tri MATCH ?',
            ['title: ${_ftsQuote(q)}'],
          ),
          'fts5_trigram_description': () => db.select(
            'SELECT rowid FROM meta_tri WHERE meta_tri MATCH ?',
            ['description: ${_ftsQuote(q)}'],
          ),
          'fts5_trigram_meta': () => db.select(
            'SELECT rowid FROM meta_tri WHERE meta_tri MATCH ?',
            [_ftsQuote(q)],
          ),
          'fts5_folded_trigram_meta': () => db.select(
            'SELECT rowid FROM meta_fold WHERE meta_fold MATCH ?',
            [_ftsQuote(q)],
          ),
          'fts5_trigram_body': () => db.select(
            'SELECT rowid FROM body_tri WHERE body_tri MATCH ?',
            [_ftsQuote(q)],
          ),
          'filter_source': () => db.select(
            'SELECT rowid FROM records WHERE feed = ? ORDER BY published '
            'DESC LIMIT 50',
            ['https://feed17.example/rss'],
          ),
          'filter_bookmarked': () => db.select(
            'SELECT rowid FROM records WHERE bookmarked = 1 ORDER BY '
            'published DESC LIMIT 50',
          ),
          'filter_date': () => db.select(
            'SELECT rowid FROM records WHERE published BETWEEN ? AND ? '
            'ORDER BY published DESC LIMIT 50',
            [1767225600 + n * 20, 1767225600 + n * 40],
          ),
          'combined_fts_source_bookmark_date': () => db.select(
            'SELECT r.rowid FROM meta_tri m JOIN records r ON r.rowid = '
            'm.rowid WHERE meta_tri MATCH ? AND r.feed = ? AND '
            'r.bookmarked = 1 AND r.published > ? ORDER BY r.published '
            'DESC LIMIT 50',
            [_ftsQuote(q), 'https://feed0.example/rss', 1767225600],
          ),
        });

        // Per-update cost: one record changed, indexes kept in step
        // (external content: delete old terms, insert new), durable commit.
        final upd = <int>[];
        final updNoIndex = <int>[];
        final r = Random(5);
        for (var k = 0; k < 30; k++) {
          final d = docs[r.nextInt(n)];
          final title = '${d.title} güncel';
          upd.add(
            _us(() {
              db.execute('BEGIN');
              for (final t in ['meta_tri', 'meta_word']) {
                db.execute(
                  "INSERT INTO $t($t, rowid, title, description, site) "
                  "SELECT 'delete', rowid, title, description, site FROM "
                  "records WHERE rowid = ?",
                  [d.i],
                );
              }
              db.execute('UPDATE records SET title = ? WHERE rowid = ?', [
                title,
                d.i,
              ]);
              for (final t in ['meta_tri', 'meta_word']) {
                db.execute(
                  'INSERT INTO $t(rowid, title, description, site) SELECT '
                  'rowid, title, description, site FROM records WHERE rowid = ?',
                  [d.i],
                );
              }
              db.execute('COMMIT');
            }),
          );
          updNoIndex.add(
            _us(() {
              db.execute('UPDATE records SET title = ? WHERE rowid = ?', [
                d.title,
                d.i,
              ]);
            }),
          );
        }
        row['update_median_us'] = {
          'with_fts_indexes': _median(upd),
          'without': _median(updNoIndex),
        };
        final integrity = db.select(
          "INSERT INTO meta_tri(meta_tri) VALUES('integrity-check')",
        );
        row['fts_integrity_check'] = integrity.isEmpty ? 'ok' : '$integrity';
        db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
      out['$n'] = row;
      // ignore: avoid_print
      print('n=$n ${jsonEncode(row['latency_median_us'])}');
    }
    final path = _env['BENCH_OUT'];
    if (path != null) {
      File(
        path,
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(out));
    }
  }, timeout: Timeout.none);
}
