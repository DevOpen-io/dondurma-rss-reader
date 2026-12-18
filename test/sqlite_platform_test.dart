import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Phase 5 J: the SQLite this platform's build links (the package's binary,
/// or the operating system's on Apple platforms) supports what the indexed
/// archive relies on. Runs on every CI desktop runner.
void main() {
  test('the linked SQLite supports WAL, FULL sync, WITHOUT ROWID, foreign '
      'keys, read-only WAL readers', () {
    final dir = Directory.systemTemp.createTempSync('sqlite_platform_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/probe.db';
    // ignore: avoid_print
    print('SQLite ${sqlite3.version.libVersion} on ${Platform.operatingSystem}');
    // Read-only connections on a WAL database need 3.22.
    expect(sqlite3.version.versionNumber, greaterThanOrEqualTo(3022000));

    final d = sqlite3.open(path);
    try {
      expect(
        '${d.select('PRAGMA journal_mode=WAL').first.values.first}'
            .toLowerCase(),
        'wal',
      );
      d.execute('PRAGMA synchronous=FULL');
      expect(d.select('PRAGMA synchronous').first.values.first, 2);
      d.execute('PRAGMA foreign_keys=ON');
      expect(d.select('PRAGMA foreign_keys').first.values.first, 1);
      d.execute('''
        CREATE TABLE p(k TEXT PRIMARY KEY) WITHOUT ROWID;
        CREATE TABLE c(k TEXT PRIMARY KEY REFERENCES p(k) ON DELETE CASCADE)
          WITHOUT ROWID;
        INSERT INTO p VALUES('a');
        INSERT INTO c VALUES('a');
        DELETE FROM p;
      ''');
      expect(d.select('SELECT count(*) AS n FROM c').first['n'], 0);
      d.execute('PRAGMA user_version=1');
      final reader = sqlite3.open(path, mode: OpenMode.readOnly);
      try {
        expect(reader.select('PRAGMA user_version').first.values.first, 1);
      } finally {
        reader.close();
      }
      final check = d.select('PRAGMA quick_check');
      expect(check.single.values.first, 'ok');
      d.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    } finally {
      d.close();
    }
  });
}
