import 'dart:io';

import 'package:hive_ce/hive.dart';

/// The whole-feed list snapshot as its own file beside the `feeds` box
/// (Phase 4 H): replaced atomically instead of appended to `feeds.hive`.
File? _file(Box box) {
  final path = box.path;
  return path == null || path.isEmpty ? null : File('$path.list-snapshot.json');
}

bool listSnapshotFileSupported(Box box) => _file(box) != null;

String? readListSnapshotFile(Box box) {
  final file = _file(box);
  if (file == null || !file.existsSync()) return null;
  try {
    return file.readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

/// Temp + flush + rename: a reader sees the old snapshot or the new one,
/// never part of one. The snapshot is a cache (refetchable): the directory
/// entry is not fsynced.
Future<void> writeListSnapshotFile(Box box, String encoded) async {
  final file = _file(box)!;
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(encoded, flush: true);
  await temp.rename(file.path);
}

Future<void> deleteListSnapshotFile(Box box) async {
  final file = _file(box);
  for (final f in [?file, if (file != null) File('${file.path}.tmp')]) {
    try {
      await f.delete();
    } on PathNotFoundException {
      // Already gone — e.g. a concurrent write renamed its temp away.
    }
  }
}
