// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'archive_db.dart';

// ignore_for_file: type=lint
class $RecordsTable extends Records with TableInfo<$RecordsTable, Record> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _publishedAtMeta = const VerificationMeta(
    'publishedAt',
  );
  @override
  late final GeneratedColumn<String> publishedAt = GeneratedColumn<String>(
    'published_at',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _generationMeta = const VerificationMeta(
    'generation',
  );
  @override
  late final GeneratedColumn<int> generation = GeneratedColumn<int>(
    'generation',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tombstonedMeta = const VerificationMeta(
    'tombstoned',
  );
  @override
  late final GeneratedColumn<bool> tombstoned = GeneratedColumn<bool>(
    'tombstoned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("tombstoned" IN (0, 1))',
    ),
  );
  static const VerificationMeta _ownersMeta = const VerificationMeta('owners');
  @override
  late final GeneratedColumn<String> owners = GeneratedColumn<String>(
    'owners',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metaMeta = const VerificationMeta('meta');
  @override
  late final GeneratedColumn<String> meta = GeneratedColumn<String>(
    'meta',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    key,
    feedUrl,
    id,
    title,
    publishedAt,
    generation,
    tombstoned,
    owners,
    meta,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'records';
  @override
  VerificationContext validateIntegrity(
    Insertable<Record> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('published_at')) {
      context.handle(
        _publishedAtMeta,
        publishedAt.isAcceptableOrUnknown(
          data['published_at']!,
          _publishedAtMeta,
        ),
      );
    }
    if (data.containsKey('generation')) {
      context.handle(
        _generationMeta,
        generation.isAcceptableOrUnknown(data['generation']!, _generationMeta),
      );
    } else if (isInserting) {
      context.missing(_generationMeta);
    }
    if (data.containsKey('tombstoned')) {
      context.handle(
        _tombstonedMeta,
        tombstoned.isAcceptableOrUnknown(data['tombstoned']!, _tombstonedMeta),
      );
    } else if (isInserting) {
      context.missing(_tombstonedMeta);
    }
    if (data.containsKey('owners')) {
      context.handle(
        _ownersMeta,
        owners.isAcceptableOrUnknown(data['owners']!, _ownersMeta),
      );
    } else if (isInserting) {
      context.missing(_ownersMeta);
    }
    if (data.containsKey('meta')) {
      context.handle(
        _metaMeta,
        meta.isAcceptableOrUnknown(data['meta']!, _metaMeta),
      );
    } else if (isInserting) {
      context.missing(_metaMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Record map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Record(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      publishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}published_at'],
      ),
      generation: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}generation'],
      )!,
      tombstoned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}tombstoned'],
      )!,
      owners: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owners'],
      )!,
      meta: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}meta'],
      )!,
    );
  }

  @override
  $RecordsTable createAlias(String alias) {
    return $RecordsTable(attachedDatabase, alias);
  }

  @override
  bool get withoutRowId => true;
}

class Record extends DataClass implements Insertable<Record> {
  final String key;
  final String feedUrl;
  final String id;
  final String? title;
  final String? publishedAt;
  final int generation;
  final bool tombstoned;
  final String owners;
  final String meta;
  const Record({
    required this.key,
    required this.feedUrl,
    required this.id,
    this.title,
    this.publishedAt,
    required this.generation,
    required this.tombstoned,
    required this.owners,
    required this.meta,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['feed_url'] = Variable<String>(feedUrl);
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    if (!nullToAbsent || publishedAt != null) {
      map['published_at'] = Variable<String>(publishedAt);
    }
    map['generation'] = Variable<int>(generation);
    map['tombstoned'] = Variable<bool>(tombstoned);
    map['owners'] = Variable<String>(owners);
    map['meta'] = Variable<String>(meta);
    return map;
  }

  RecordsCompanion toCompanion(bool nullToAbsent) {
    return RecordsCompanion(
      key: Value(key),
      feedUrl: Value(feedUrl),
      id: Value(id),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      publishedAt: publishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(publishedAt),
      generation: Value(generation),
      tombstoned: Value(tombstoned),
      owners: Value(owners),
      meta: Value(meta),
    );
  }

  factory Record.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Record(
      key: serializer.fromJson<String>(json['key']),
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String?>(json['title']),
      publishedAt: serializer.fromJson<String?>(json['publishedAt']),
      generation: serializer.fromJson<int>(json['generation']),
      tombstoned: serializer.fromJson<bool>(json['tombstoned']),
      owners: serializer.fromJson<String>(json['owners']),
      meta: serializer.fromJson<String>(json['meta']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'feedUrl': serializer.toJson<String>(feedUrl),
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String?>(title),
      'publishedAt': serializer.toJson<String?>(publishedAt),
      'generation': serializer.toJson<int>(generation),
      'tombstoned': serializer.toJson<bool>(tombstoned),
      'owners': serializer.toJson<String>(owners),
      'meta': serializer.toJson<String>(meta),
    };
  }

  Record copyWith({
    String? key,
    String? feedUrl,
    String? id,
    Value<String?> title = const Value.absent(),
    Value<String?> publishedAt = const Value.absent(),
    int? generation,
    bool? tombstoned,
    String? owners,
    String? meta,
  }) => Record(
    key: key ?? this.key,
    feedUrl: feedUrl ?? this.feedUrl,
    id: id ?? this.id,
    title: title.present ? title.value : this.title,
    publishedAt: publishedAt.present ? publishedAt.value : this.publishedAt,
    generation: generation ?? this.generation,
    tombstoned: tombstoned ?? this.tombstoned,
    owners: owners ?? this.owners,
    meta: meta ?? this.meta,
  );
  Record copyWithCompanion(RecordsCompanion data) {
    return Record(
      key: data.key.present ? data.key.value : this.key,
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      publishedAt: data.publishedAt.present
          ? data.publishedAt.value
          : this.publishedAt,
      generation: data.generation.present
          ? data.generation.value
          : this.generation,
      tombstoned: data.tombstoned.present
          ? data.tombstoned.value
          : this.tombstoned,
      owners: data.owners.present ? data.owners.value : this.owners,
      meta: data.meta.present ? data.meta.value : this.meta,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Record(')
          ..write('key: $key, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('publishedAt: $publishedAt, ')
          ..write('generation: $generation, ')
          ..write('tombstoned: $tombstoned, ')
          ..write('owners: $owners, ')
          ..write('meta: $meta')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    key,
    feedUrl,
    id,
    title,
    publishedAt,
    generation,
    tombstoned,
    owners,
    meta,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Record &&
          other.key == this.key &&
          other.feedUrl == this.feedUrl &&
          other.id == this.id &&
          other.title == this.title &&
          other.publishedAt == this.publishedAt &&
          other.generation == this.generation &&
          other.tombstoned == this.tombstoned &&
          other.owners == this.owners &&
          other.meta == this.meta);
}

class RecordsCompanion extends UpdateCompanion<Record> {
  final Value<String> key;
  final Value<String> feedUrl;
  final Value<String> id;
  final Value<String?> title;
  final Value<String?> publishedAt;
  final Value<int> generation;
  final Value<bool> tombstoned;
  final Value<String> owners;
  final Value<String> meta;
  const RecordsCompanion({
    this.key = const Value.absent(),
    this.feedUrl = const Value.absent(),
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.publishedAt = const Value.absent(),
    this.generation = const Value.absent(),
    this.tombstoned = const Value.absent(),
    this.owners = const Value.absent(),
    this.meta = const Value.absent(),
  });
  RecordsCompanion.insert({
    required String key,
    required String feedUrl,
    required String id,
    this.title = const Value.absent(),
    this.publishedAt = const Value.absent(),
    required int generation,
    required bool tombstoned,
    required String owners,
    required String meta,
  }) : key = Value(key),
       feedUrl = Value(feedUrl),
       id = Value(id),
       generation = Value(generation),
       tombstoned = Value(tombstoned),
       owners = Value(owners),
       meta = Value(meta);
  static Insertable<Record> custom({
    Expression<String>? key,
    Expression<String>? feedUrl,
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? publishedAt,
    Expression<int>? generation,
    Expression<bool>? tombstoned,
    Expression<String>? owners,
    Expression<String>? meta,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (feedUrl != null) 'feed_url': feedUrl,
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (publishedAt != null) 'published_at': publishedAt,
      if (generation != null) 'generation': generation,
      if (tombstoned != null) 'tombstoned': tombstoned,
      if (owners != null) 'owners': owners,
      if (meta != null) 'meta': meta,
    });
  }

  RecordsCompanion copyWith({
    Value<String>? key,
    Value<String>? feedUrl,
    Value<String>? id,
    Value<String?>? title,
    Value<String?>? publishedAt,
    Value<int>? generation,
    Value<bool>? tombstoned,
    Value<String>? owners,
    Value<String>? meta,
  }) {
    return RecordsCompanion(
      key: key ?? this.key,
      feedUrl: feedUrl ?? this.feedUrl,
      id: id ?? this.id,
      title: title ?? this.title,
      publishedAt: publishedAt ?? this.publishedAt,
      generation: generation ?? this.generation,
      tombstoned: tombstoned ?? this.tombstoned,
      owners: owners ?? this.owners,
      meta: meta ?? this.meta,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (publishedAt.present) {
      map['published_at'] = Variable<String>(publishedAt.value);
    }
    if (generation.present) {
      map['generation'] = Variable<int>(generation.value);
    }
    if (tombstoned.present) {
      map['tombstoned'] = Variable<bool>(tombstoned.value);
    }
    if (owners.present) {
      map['owners'] = Variable<String>(owners.value);
    }
    if (meta.present) {
      map['meta'] = Variable<String>(meta.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecordsCompanion(')
          ..write('key: $key, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('publishedAt: $publishedAt, ')
          ..write('generation: $generation, ')
          ..write('tombstoned: $tombstoned, ')
          ..write('owners: $owners, ')
          ..write('meta: $meta')
          ..write(')'))
        .toString();
  }
}

class $BodiesTable extends Bodies with TableInfo<$BodiesTable, Body> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BodiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, body];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'bodies';
  @override
  VerificationContext validateIntegrity(
    Insertable<Body> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Body map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Body(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
    );
  }

  @override
  $BodiesTable createAlias(String alias) {
    return $BodiesTable(attachedDatabase, alias);
  }

  @override
  bool get withoutRowId => true;
}

class Body extends DataClass implements Insertable<Body> {
  final String key;
  final String body;
  const Body({required this.key, required this.body});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['body'] = Variable<String>(body);
    return map;
  }

  BodiesCompanion toCompanion(bool nullToAbsent) {
    return BodiesCompanion(key: Value(key), body: Value(body));
  }

  factory Body.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Body(
      key: serializer.fromJson<String>(json['key']),
      body: serializer.fromJson<String>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'body': serializer.toJson<String>(body),
    };
  }

  Body copyWith({String? key, String? body}) =>
      Body(key: key ?? this.key, body: body ?? this.body);
  Body copyWithCompanion(BodiesCompanion data) {
    return Body(
      key: data.key.present ? data.key.value : this.key,
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Body(')
          ..write('key: $key, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, body);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Body && other.key == this.key && other.body == this.body);
}

class BodiesCompanion extends UpdateCompanion<Body> {
  final Value<String> key;
  final Value<String> body;
  const BodiesCompanion({
    this.key = const Value.absent(),
    this.body = const Value.absent(),
  });
  BodiesCompanion.insert({required String key, required String body})
    : key = Value(key),
      body = Value(body);
  static Insertable<Body> custom({
    Expression<String>? key,
    Expression<String>? body,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (body != null) 'body': body,
    });
  }

  BodiesCompanion copyWith({Value<String>? key, Value<String>? body}) {
    return BodiesCompanion(key: key ?? this.key, body: body ?? this.body);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BodiesCompanion(')
          ..write('key: $key, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }
}

abstract class _$ArchiveDb extends GeneratedDatabase {
  _$ArchiveDb(QueryExecutor e) : super(e);
  $ArchiveDbManager get managers => $ArchiveDbManager(this);
  late final $RecordsTable records = $RecordsTable(this);
  late final $BodiesTable bodies = $BodiesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [records, bodies];
}

typedef $$RecordsTableCreateCompanionBuilder =
    RecordsCompanion Function({
      required String key,
      required String feedUrl,
      required String id,
      Value<String?> title,
      Value<String?> publishedAt,
      required int generation,
      required bool tombstoned,
      required String owners,
      required String meta,
    });
typedef $$RecordsTableUpdateCompanionBuilder =
    RecordsCompanion Function({
      Value<String> key,
      Value<String> feedUrl,
      Value<String> id,
      Value<String?> title,
      Value<String?> publishedAt,
      Value<int> generation,
      Value<bool> tombstoned,
      Value<String> owners,
      Value<String> meta,
    });

class $$RecordsTableFilterComposer
    extends Composer<_$ArchiveDb, $RecordsTable> {
  $$RecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get generation => $composableBuilder(
    column: $table.generation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get tombstoned => $composableBuilder(
    column: $table.tombstoned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get owners => $composableBuilder(
    column: $table.owners,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get meta => $composableBuilder(
    column: $table.meta,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecordsTableOrderingComposer
    extends Composer<_$ArchiveDb, $RecordsTable> {
  $$RecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get generation => $composableBuilder(
    column: $table.generation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get tombstoned => $composableBuilder(
    column: $table.tombstoned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get owners => $composableBuilder(
    column: $table.owners,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get meta => $composableBuilder(
    column: $table.meta,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecordsTableAnnotationComposer
    extends Composer<_$ArchiveDb, $RecordsTable> {
  $$RecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get generation => $composableBuilder(
    column: $table.generation,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get tombstoned => $composableBuilder(
    column: $table.tombstoned,
    builder: (column) => column,
  );

  GeneratedColumn<String> get owners =>
      $composableBuilder(column: $table.owners, builder: (column) => column);

  GeneratedColumn<String> get meta =>
      $composableBuilder(column: $table.meta, builder: (column) => column);
}

class $$RecordsTableTableManager
    extends
        RootTableManager<
          _$ArchiveDb,
          $RecordsTable,
          Record,
          $$RecordsTableFilterComposer,
          $$RecordsTableOrderingComposer,
          $$RecordsTableAnnotationComposer,
          $$RecordsTableCreateCompanionBuilder,
          $$RecordsTableUpdateCompanionBuilder,
          (Record, BaseReferences<_$ArchiveDb, $RecordsTable, Record>),
          Record,
          PrefetchHooks Function()
        > {
  $$RecordsTableTableManager(_$ArchiveDb db, $RecordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> feedUrl = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String?> publishedAt = const Value.absent(),
                Value<int> generation = const Value.absent(),
                Value<bool> tombstoned = const Value.absent(),
                Value<String> owners = const Value.absent(),
                Value<String> meta = const Value.absent(),
              }) => RecordsCompanion(
                key: key,
                feedUrl: feedUrl,
                id: id,
                title: title,
                publishedAt: publishedAt,
                generation: generation,
                tombstoned: tombstoned,
                owners: owners,
                meta: meta,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String feedUrl,
                required String id,
                Value<String?> title = const Value.absent(),
                Value<String?> publishedAt = const Value.absent(),
                required int generation,
                required bool tombstoned,
                required String owners,
                required String meta,
              }) => RecordsCompanion.insert(
                key: key,
                feedUrl: feedUrl,
                id: id,
                title: title,
                publishedAt: publishedAt,
                generation: generation,
                tombstoned: tombstoned,
                owners: owners,
                meta: meta,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RecordsTable, Record>(table),
                  BaseReferences<_$ArchiveDb, $RecordsTable, Record>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ArchiveDb,
      $RecordsTable,
      Record,
      $$RecordsTableFilterComposer,
      $$RecordsTableOrderingComposer,
      $$RecordsTableAnnotationComposer,
      $$RecordsTableCreateCompanionBuilder,
      $$RecordsTableUpdateCompanionBuilder,
      (Record, BaseReferences<_$ArchiveDb, $RecordsTable, Record>),
      Record,
      PrefetchHooks Function()
    >;
typedef $$BodiesTableCreateCompanionBuilder =
    BodiesCompanion Function({required String key, required String body});
typedef $$BodiesTableUpdateCompanionBuilder =
    BodiesCompanion Function({Value<String> key, Value<String> body});

class $$BodiesTableFilterComposer extends Composer<_$ArchiveDb, $BodiesTable> {
  $$BodiesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BodiesTableOrderingComposer
    extends Composer<_$ArchiveDb, $BodiesTable> {
  $$BodiesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BodiesTableAnnotationComposer
    extends Composer<_$ArchiveDb, $BodiesTable> {
  $$BodiesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);
}

class $$BodiesTableTableManager
    extends
        RootTableManager<
          _$ArchiveDb,
          $BodiesTable,
          Body,
          $$BodiesTableFilterComposer,
          $$BodiesTableOrderingComposer,
          $$BodiesTableAnnotationComposer,
          $$BodiesTableCreateCompanionBuilder,
          $$BodiesTableUpdateCompanionBuilder,
          (Body, BaseReferences<_$ArchiveDb, $BodiesTable, Body>),
          Body,
          PrefetchHooks Function()
        > {
  $$BodiesTableTableManager(_$ArchiveDb db, $BodiesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BodiesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BodiesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BodiesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> body = const Value.absent(),
              }) => BodiesCompanion(key: key, body: body),
          createCompanionCallback:
              ({required String key, required String body}) =>
                  BodiesCompanion.insert(key: key, body: body),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BodiesTable, Body>(table),
                  BaseReferences<_$ArchiveDb, $BodiesTable, Body>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BodiesTableProcessedTableManager =
    ProcessedTableManager<
      _$ArchiveDb,
      $BodiesTable,
      Body,
      $$BodiesTableFilterComposer,
      $$BodiesTableOrderingComposer,
      $$BodiesTableAnnotationComposer,
      $$BodiesTableCreateCompanionBuilder,
      $$BodiesTableUpdateCompanionBuilder,
      (Body, BaseReferences<_$ArchiveDb, $BodiesTable, Body>),
      Body,
      PrefetchHooks Function()
    >;

class $ArchiveDbManager {
  final _$ArchiveDb _db;
  $ArchiveDbManager(this._db);
  $$RecordsTableTableManager get records =>
      $$RecordsTableTableManager(_db, _db.records);
  $$BodiesTableTableManager get bodies =>
      $$BodiesTableTableManager(_db, _db.bodies);
}
