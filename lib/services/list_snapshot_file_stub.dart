import 'package:hive_ce/hive.dart';

/// No file system on the web: the list snapshot stays a Hive value.
bool listSnapshotFileSupported(Box box) => false;

String? readListSnapshotFile(Box box) => null;

Future<void> writeListSnapshotFile(Box box, String encoded) =>
    throw UnsupportedError('no list snapshot file on the web');

Future<void> deleteListSnapshotFile(Box box) async {}
