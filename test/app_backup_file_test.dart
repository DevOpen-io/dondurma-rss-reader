import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/services/app_backup.dart';
import 'package:ice_cream_rss_reader/services/opml_service.dart';

/// Stands in for the native open/save dialogs.
class _FakeFileSelector extends FileSelectorPlatform {
  XFile? picked;
  String? savePath;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => picked;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => savePath == null ? null : FileSaveLocation(savePath!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FileSelectorPlatform original;
  late _FakeFileSelector picker;
  late Directory root;

  setUp(() async {
    original = FileSelectorPlatform.instance;
    picker = _FakeFileSelector();
    FileSelectorPlatform.instance = picker;
    root = await Directory.systemTemp.createTemp('backup-file-');
  });
  tearDown(() async {
    FileSelectorPlatform.instance = original;
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  // Desktop and iOS: file_selector (Android reads through the app's own
  // channel, below). `XFile.readAsString` decodes Latin-1 whatever
  // encoding it is given; backups are UTF-8.
  group('pickBackupFile', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);

    test('reads a picked file as UTF-8', () async {
      const json = '{"category":"Dünya Haberleri","tag":"çay ☕"}';
      picker.picked = XFile.fromData(utf8.encode(json), name: 'b.json');

      expect(await pickBackupFile(), json);
    });

    test('is null when the user cancels', () async {
      expect(await pickBackupFile(), isNull);
    });
  });

  test('OPML import reads a picked file as UTF-8', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    picker.picked = XFile.fromData(
      utf8.encode(
        '<opml version="2.0"><body><outline text="Gündem">'
        '<outline text="Haber Türk" xmlUrl="https://h.test/rss" />'
        '</outline></body></opml>',
      ),
      name: 'subs.opml',
    );

    final subs = await OpmlService().importOpml();

    expect(subs.single.name, 'Haber Türk');
    expect(subs.single.category, 'Gündem');
  });

  group('saveBackupFile on desktop', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);

    test('writes the chosen file, adding .json', () async {
      picker.savePath = '${root.path}/mine';

      expect(await saveBackupFile('{"ü":1}'), isTrue);
      expect(File('${root.path}/mine.json').readAsStringSync(), '{"ü":1}');
    });

    test('is null when the user cancels', () async {
      expect(await saveBackupFile('{}'), isNull);
    });

    test('is false when the file cannot be written', () async {
      picker.savePath = '${root.path}/missing/dir/b.json';

      expect(await saveBackupFile('{}'), isFalse);
    });
  });

  // iPad presents the share sheet as a popover; without an anchor inside
  // the screen the plugin fails and the export reports an error.
  test('the share sheet gets the anchor it is given', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    Map<Object?, Object?>? sent;
    messenger.setMockMethodCallHandler(share, (call) async {
      sent = call.arguments as Map<Object?, Object?>;
      return 'done';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(share, null);
    });

    final saved = await saveBackupFile(
      '{}',
      shareOrigin: const Rect.fromLTWH(0, 100, 400, 60),
    );

    expect(saved, isTrue);
    expect(sent, containsPair('originY', 100.0));
    expect(sent, containsPair('originWidth', 400.0));
    expect(sent, containsPair('originHeight', 60.0));
  });

  test('the OPML share sheet gets its anchor too (#83)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    Map<Object?, Object?>? sent;
    messenger.setMockMethodCallHandler(share, (call) async {
      sent = call.arguments as Map<Object?, Object?>;
      return 'done';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(share, null);
    });

    await OpmlService().exportOpml(
      const [],
      shareOrigin: const Rect.fromLTWH(0, 100, 400, 60),
    );
    expect(sent, containsPair('originWidth', 400.0));
  });

  // Android: the system "save as" dialog (Storage Access Framework) through
  // the app's own channel; the share sheet stays the other option.
  group('save to device on Android', () {
    const files = MethodChannel('io.devopen.dondurma/files');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;
    Object? Function() reply = () => true;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      calls = [];
      reply = () => true;
      messenger.setMockMethodCallHandler(files, (call) async {
        calls.add(call);
        return reply();
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(files, null));

    test('a backup goes to the file the user picks', () async {
      expect(await saveBackupFile('{"ü":1}', toDevice: true), isTrue);

      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(calls.single.method, 'saveFile');
      expect(
        args['name'],
        matches(RegExp(r'^dondurma-backup-\d{4}-\d{2}-\d{2}\.json$')),
      );
      expect(args['mimeType'], 'application/json');
      expect(utf8.decode(args['bytes'] as Uint8List), '{"ü":1}');
    });

    test('a cancelled save is null, a failed one false', () async {
      reply = () => null;
      expect(await saveBackupFile('{}', toDevice: true), isNull);
      reply = () => throw PlatformException(code: 'unavailable');
      expect(await saveBackupFile('{}', toDevice: true), isFalse);
    });

    test('OPML export saves the subscriptions file', () async {
      final subs = [
        FeedSubscription(
          url: 'https://h.test/rss',
          name: 'Haber Türk',
          category: 'Gündem',
        ),
      ];
      expect(await OpmlService().exportOpml(subs, toDevice: true), isTrue);

      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args['name'], 'dondurma_subscriptions.opml');
      expect(args['mimeType'], 'text/x-opml');
      expect(utf8.decode(args['bytes'] as Uint8List), contains('Haber Türk'));

      reply = () => null;
      expect(await OpmlService().exportOpml(subs, toDevice: true), isNull);
    });
  });

  // D-2: on a Xiaomi (HyperOS, Android 14) the Downloads provider reports
  // 0 B for a backup the app saved itself through the "save as" dialog;
  // file_selector sized its read from that and handed over no bytes, so
  // the app's own backup was "not a Dondurma backup". The picked file is
  // now read to its end by the app's channel, whatever size is reported.
  group('restore reads the whole picked file on Android (D-2)', () {
    const files = MethodChannel('io.devopen.dondurma/files');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;
    Object? Function() reply = () => null;
    final backup = _backupJson(bookmarks: 300);

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      calls = [];
      messenger.setMockMethodCallHandler(files, (call) async {
        calls.add(call);
        return reply();
      });
      // What file_selector handed over for such a file: its reported size,
      // 0 bytes.
      picker.picked = XFile.fromData(Uint8List(0), name: 'b.json');
    });
    tearDown(() => messenger.setMockMethodCallHandler(files, null));

    test('a file the provider reports as 0 B is read whole', () async {
      reply = () => utf8.encode(backup);

      final picked = await pickBackupFile();

      expect(picked, backup);
      checkAppBackup(picked!);
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(calls.single.method, 'openFile');
      expect(args['maxBytes'], AppBackup.maxBytes);
      expect(args['mimeTypes'], contains('application/json'));
    });

    test('the exact bytes a save to device wrote restore', () async {
      Uint8List? saved;
      reply = () => saved;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'saveFile') {
          saved =
              (call.arguments as Map<Object?, Object?>)['bytes'] as Uint8List;
          return true;
        }
        return saved;
      });

      expect(await saveBackupFile(backup, toDevice: true), isTrue);
      final picked = await pickBackupFile();

      expect(picked, backup);
      checkAppBackup(picked!);
    });

    test('cancelling is null', () async {
      reply = () => null;
      expect(await pickBackupFile(), isNull);
    });

    test('a read failure is unreadable, not an invalid backup', () async {
      for (final code in ['io', 'permission', 'unavailable']) {
        reply = () => throw PlatformException(code: code);
        await expectLater(
          pickBackupFile(),
          throwsA(
            isA<BackupException>().having(
              (e) => e.problem,
              'problem',
              BackupProblem.unreadable,
            ),
          ),
        );
      }
    });

    test('a file over the limit is too large', () async {
      reply = () => throw PlatformException(code: 'tooLarge');
      await expectLater(
        pickBackupFile(),
        throwsA(
          isA<BackupException>().having(
            (e) => e.problem,
            'problem',
            BackupProblem.tooLarge,
          ),
        ),
      );
    });

    test('empty, truncated or non-UTF-8 content is not a backup', () async {
      for (final bytes in [
        Uint8List(0),
        utf8.encode(backup.substring(0, backup.length ~/ 2)),
        Uint8List.fromList([0xff, 0xfe, 0x00]),
      ]) {
        reply = () => bytes;
        await expectLater(
          () async => checkAppBackup((await pickBackupFile())!),
          throwsA(
            isA<BackupException>().having(
              (e) => e.problem,
              'problem',
              BackupProblem.notABackup,
            ),
          ),
        );
      }
    });

    test('OPML import also reads the whole file', () async {
      reply = () => utf8.encode(
        '<opml version="2.0"><body>'
        '<outline text="Haber Türk" xmlUrl="https://h.test/rss" />'
        '</body></opml>',
      );

      final subs = await OpmlService().importOpml();

      expect(subs.single.name, 'Haber Türk');
      expect(
        (calls.single.arguments as Map<Object?, Object?>)['maxBytes'],
        OpmlService.maxImportBytes,
      );
    });
  });

  group('restore elsewhere refuses a file over the limit', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);

    test('a reported size over the limit is refused before reading', () async {
      picker.picked = _SizedXFile(AppBackup.maxBytes + 1);
      await expectLater(
        pickBackupFile(),
        throwsA(
          isA<BackupException>().having(
            (e) => e.problem,
            'problem',
            BackupProblem.tooLarge,
          ),
        ),
      );
    });
  });
}

/// A file whose reported length is [reported]; reading it is a test error.
class _SizedXFile extends XFile {
  _SizedXFile(this.reported) : super.fromData(Uint8List(0), name: 'big.json');
  final int reported;
  @override
  Future<int> length() async => reported;
  @override
  Future<Uint8List> readAsBytes() => throw StateError('read past the limit');
}

/// A valid backup with [bookmarks] bookmarks carrying Turkish text.
String _backupJson({required int bookmarks}) => jsonEncode({
  'format': AppBackup.format,
  'version': AppBackup.version,
  'createdAt': '2026-12-17T00:00:00.000',
  'settings': <String, Object?>{},
  'subscriptions': <Object?>[],
  'bookmarks': [
    for (var i = 0; i < bookmarks; i++)
      {
        'id': 'id-$i',
        'feedUrl': 'https://acceptance.invalid/feed.xml',
        'title': 'Makale $i: güneş öğrenci',
        'link': 'https://acceptance.invalid/$i',
        'description': '<p>${'şehir kütüphane ' * 40}</p>',
        'pubDate': '2026-01-01T00:00:00.000',
        'tags': i.isEven ? ['alpha'] : <String>[],
      },
  ],
  'readItems': [
    ['https://acceptance.invalid/feed.xml', 'id-0'],
  ],
});
