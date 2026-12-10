// Pure Dart helper run as a fresh `dart run` process: one app launch's
// storage claim, without Flutter.
//
// Protocol: prints {"event":"ready"}, waits for a stdin line, tries the lock
// once and prints acquired / busy / error. An owner holds until the next
// stdin line (or a kill) and then exits normally, never closing the lock
// itself: process exit releases it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ice_cream_rss_reader/services/storage_instance_lock.dart';

Future<void> _event(String event, [String? detail]) async {
  stdout.writeln(jsonEncode({'event': event, 'detail': ?detail}));
  await stdout.flush();
}

Future<void> main(List<String> args) async {
  final commands = StreamIterator(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  await _event('ready');
  await commands.moveNext();
  final bool owned;
  try {
    owned = StorageInstanceLock.tryAcquire(args[0]);
  } on FileSystemException catch (error) {
    await _event('error', error.toString());
    exit(1);
  }
  if (!owned) {
    await _event('busy');
    exit(0);
  }
  await _event('acquired');
  await commands.moveNext();
  exit(0);
}
