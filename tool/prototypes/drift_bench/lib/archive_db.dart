import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'archive_db.g.dart';

/// The same two tables as SqliteCandidate in
/// tool/benchmarks/phase4_storage_compare_test.dart.
class Records extends Table {
  TextColumn get key => text()();
  TextColumn get feedUrl => text()();
  TextColumn get id => text()();
  TextColumn get title => text().nullable()();
  TextColumn get publishedAt => text().nullable()();
  IntColumn get generation => integer()();
  BoolColumn get tombstoned => boolean()();
  TextColumn get owners => text()();
  TextColumn get meta => text()();

  @override
  Set<Column> get primaryKey => {key};

  @override
  bool get withoutRowId => true;
}

class Bodies extends Table {
  TextColumn get key => text()();
  TextColumn get body => text()();

  @override
  Set<Column> get primaryKey => {key};

  @override
  bool get withoutRowId => true;
}

@DriftDatabase(tables: [Records, Bodies])
class ArchiveDb extends _$ArchiveDb {
  ArchiveDb(super.e);

  /// WAL + synchronous=FULL: every commit fsynced, as in the other
  /// candidates. [background]: Drift's own worker isolate.
  factory ArchiveDb.open(String path, {bool background = false}) {
    void setup(dynamic db) {
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('PRAGMA busy_timeout=2000');
    }

    final file = File(path);
    return ArchiveDb(
      background
          ? NativeDatabase.createInBackground(file, setup: setup)
          : NativeDatabase(file, setup: setup),
    );
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX records_published ON records(published_at DESC)',
      );
    },
  );
}
