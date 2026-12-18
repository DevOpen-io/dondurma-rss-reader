import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart'
    show Uint8List, debugPrint, kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/feed_item.dart';
import '../models/feed_subscription.dart';
import '../providers/bookmark_provider.dart';
import '../providers/feed_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/subscription_provider.dart';
import '../utils/platform_caps.dart';
import 'device_files.dart';
import 'restore_coordinator.dart';
import 'restore_journal.dart';

/// The JSON document of a whole-app backup (#65): subscriptions with their
/// folders, settings, bookmarks with the article as saved, and read marks.
/// Images are left out; restored bookmarks are prepared again by the offline
/// pipeline. Nothing secret is stored.
abstract final class AppBackup {
  static const format = 'dondurma-backup';
  static const version = 1;

  /// A picked file larger than this is refused before it is decoded. Far
  /// above real backups (5000 bookmarks with 4 KB bodies are ~23 MB).
  static const maxBytes = 128 << 20;
}

/// [unreadable] and [tooLarge]: the file could not be read whole, so
/// nothing can be said about its content (D-2).
enum BackupProblem { notABackup, tooNew, unreadable, tooLarge }

class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;

  @override
  String toString() => 'BackupException(${problem.name})';
}

/// How many feeds and bookmarks a restore added.
typedef RestoreSummary = ({int feeds, int bookmarks});

String exportAppBackup({
  required SettingsProvider settings,
  required SubscriptionProvider subscriptions,
  required BookmarkProvider bookmarks,
  required FeedProvider feed,
}) {
  final folders = subscriptions.folderBackup;
  return const JsonEncoder.withIndent(' ').convert({
    'format': AppBackup.format,
    'version': AppBackup.version,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'settings': settings.backupValues(),
    // A restored feed starts a new notification history, so the
    // device-local epoch stays behind.
    'subscriptions': [
      for (final sub in subscriptions.subscriptions)
        sub.toJson()..remove('notificationEpoch'),
    ],
    'customCategories': folders.custom,
    'categoryIcons': folders.icons,
    'categoryOrder': folders.order,
    'bookmarks': [
      for (final item in bookmarks.bookmarkedItems)
        {...item.toJson(), 'tags': bookmarks.tagsOf(item)},
    ],
    'readItems': [
      for (final (feedUrl, id) in feed.readRefs) [feedUrl, id],
    ],
  });
}

/// Restores [json] on top of the current data: feeds, folders, bookmarks
/// and read marks are added where missing, settings are replaced.
///
/// All or nothing: the whole document is validated first (a
/// [BackupException] changes nothing), then the pre-restore state is
/// journaled ([RestoreJournal]) before the first write. A step that fails
/// rolls every box back to that state, reloads the providers from it and
/// rethrows; process death mid-restore is rolled back at the next start.
/// Side effects that would outlive a rollback — the restored bookmarks'
/// durable records — start only after the commit.
Future<RestoreSummary> restoreAppBackup(
  String json, {
  required SettingsProvider settings,
  required SubscriptionProvider subscriptions,
  required BookmarkProvider bookmarks,
  required FeedProvider feed,
}) async {
  final backup = _parse(json);
  return RestoreCoordinator.run(
    quiesce: feed.quiesceForRestore,
    body: () => _restore(
      backup,
      settings: settings,
      subscriptions: subscriptions,
      bookmarks: bookmarks,
      feed: feed,
    ),
  );
}

Future<RestoreSummary> _restore(
  _Backup backup, {
  required SettingsProvider settings,
  required SubscriptionProvider subscriptions,
  required BookmarkProvider bookmarks,
  required FeedProvider feed,
}) async {
  // Durable before the first write; when it cannot be written nothing
  // changed.
  await RestoreJournal.begin();
  final committed = Completer<bool>();
  try {
    await _restoreStep(RestoreStep.folders);
    await subscriptions.restoreFolders(
      custom: backup.customCategories,
      icons: backup.categoryIcons,
      order: backup.categoryOrder,
    );
    await _restoreStep(RestoreStep.subscriptions);
    final feeds = await subscriptions.importFeeds(backup.subscriptions);
    await _restoreStep(RestoreStep.bookmarks);
    final added = await bookmarks.restoreBookmarks(
      backup.bookmarks,
      registerAfter: committed.future,
    );
    await _restoreStep(RestoreStep.tags);
    for (final (item, tags) in backup.bookmarkTags) {
      if (bookmarks.tagsOf(item).isEmpty) await bookmarks.setTags(item, tags);
    }
    await _restoreStep(RestoreStep.readState);
    feed.restoreReadRefs(backup.readItems);
    await feed.flushReadStates();
    // Settings last: restored bookmarks register under them (full text
    // follows `autoFullText`).
    await _restoreStep(RestoreStep.settings);
    await settings.restoreBackupValues(backup.settings);
    await _restoreStep(RestoreStep.commit);
    await RestoreJournal.commit();
    committed.complete(true);
    return (feeds: feeds, bookmarks: added);
  } catch (error) {
    if (!committed.isCompleted) committed.complete(false);
    if (debugSimulateCrashOnRestoreFailure) rethrow;
    var rolledBack = false;
    for (var attempt = 0; attempt < 2 && !rolledBack; attempt++) {
      try {
        await RestoreJournal.rollback();
        rolledBack = true;
      } catch (_) {
        debugPrint('Restore rollback failed (attempt ${attempt + 1})');
      }
    }
    // Memory follows storage: whatever the boxes hold now.
    settings.reloadFromStorage();
    subscriptions.reloadFromStorage();
    bookmarks.reloadFromStorage();
    feed.reloadReadStateFromStorage();
    // Half-restored boxes with a record still present: the app must not go
    // on writing them — a later rollback would erase those writes.
    if (!rolledBack) throw const RestoreUnresolved();
    rethrow;
  }
}

/// A failed restore whose rollback failed too: the boxes are half restored
/// and the record stays. The app must stop writing and resolve it
/// (RestoreJournal.recover) before going on.
class RestoreUnresolved implements Exception {
  const RestoreUnresolved();
  @override
  String toString() => 'RestoreUnresolved';
}

/// Persistence boundaries of [restoreAppBackup], for fault injection.
enum RestoreStep {
  folders,
  subscriptions,
  bookmarks,
  tags,
  readState,
  settings,
  commit,
}

/// Test seam: runs before each [RestoreStep]; throwing there fails the
/// restore at that boundary.
@visibleForTesting
Future<void> Function(RestoreStep step)? debugRestoreStepHook;

/// Test seam: a failure skips the in-process rollback, leaving the journal
/// and half-written boxes exactly as process death would.
@visibleForTesting
bool debugSimulateCrashOnRestoreFailure = false;

Future<void> _restoreStep(RestoreStep step) async {
  await debugRestoreStepHook?.call(step);
}

/// Throws the [BackupException] a restore of [json] would, without
/// changing anything.
void checkAppBackup(String json) => _parse(json);

typedef _Backup = ({
  Map<String, Object?> settings,
  List<FeedSubscription> subscriptions,
  List<String> customCategories,
  Map<String, Object?> categoryIcons,
  List<String> categoryOrder,
  List<FeedItem> bookmarks,
  List<(FeedItem, List<String>)> bookmarkTags,
  List<(String, String)> readItems,
});

_Backup _parse(String json) {
  const notABackup = BackupException(BackupProblem.notABackup);
  final Object? doc;
  try {
    doc = jsonDecode(json);
  } on FormatException {
    throw notABackup;
  }
  if (doc is! Map<String, dynamic> || doc['format'] != AppBackup.format) {
    throw notABackup;
  }
  final Map<String, dynamic> map = doc;
  final version = map['version'];
  if (version is! int) throw notABackup;
  if (version > AppBackup.version) {
    throw const BackupException(BackupProblem.tooNew);
  }
  try {
    List<dynamic> list(String key) => map[key] as List<dynamic>? ?? const [];
    return (
      settings: map['settings'] as Map<String, dynamic>? ?? const {},
      subscriptions: [
        for (final raw in list('subscriptions'))
          _subscription(raw as Map<String, dynamic>),
      ],
      customCategories: list('customCategories').cast<String>().toList(),
      categoryIcons: map['categoryIcons'] as Map<String, dynamic>? ?? const {},
      categoryOrder: list('categoryOrder').cast<String>().toList(),
      bookmarks: [
        for (final raw in list('bookmarks'))
          _bookmark(raw as Map<String, dynamic>),
      ],
      bookmarkTags: [
        for (final raw in list('bookmarks'))
          if ((raw as Map<String, dynamic>)['tags'] case final List tags
              when tags.isNotEmpty)
            (_bookmark(raw), tags.cast<String>().toList()),
      ],
      readItems: [
        for (final raw in list('readItems'))
          if (raw case [final String feedUrl, final String id]) (feedUrl, id),
      ],
    );
  } on BackupException {
    rethrow;
  } catch (_) {
    // Wrong types anywhere (a cast or a missing required field).
    throw notABackup;
  }
}

FeedSubscription _subscription(Map<String, dynamic> json) {
  final parsed = FeedSubscription.fromJson(json);
  final uri = Uri.tryParse(parsed.url);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const BackupException(BackupProblem.notABackup);
  }
  // A fresh notification epoch: the first fetch initializes silently.
  return FeedSubscription(
    url: parsed.url,
    name: parsed.name,
    category: parsed.category,
    notificationsEnabled: parsed.notificationsEnabled,
    fullTextEnabled: parsed.fullTextEnabled,
    excludedKeywords: parsed.excludedKeywords,
    onlyKeywords: parsed.onlyKeywords,
    refreshIntervalMinutes: parsed.refreshIntervalMinutes,
    speechLanguage: parsed.speechLanguage,
  );
}

FeedItem _bookmark(Map<String, dynamic> json) {
  final item = FeedItem.fromJson(json);
  if (item.id.isEmpty || item.feedUrl.isEmpty) {
    throw const BackupException(BackupProblem.notABackup);
  }
  return item;
}

/// Saves a backup file: the native save dialog on desktop, the share sheet
/// on mobile (as OPML export does), or with [toDevice] the Android system
/// save dialog. [shareOrigin] anchors the share sheet,
/// which iPad presents as a popover and refuses to open without one.
/// Returns `true` when saved or shared, null when the user cancelled,
/// `false` on an error.
Future<bool?> saveBackupFile(
  String json, {
  Rect? shareOrigin,
  bool toDevice = false,
}) async {
  final date = DateTime.now().toIso8601String().substring(0, 10);
  final name = 'dondurma-backup-$date.json';
  if (toDevice) {
    return DeviceFiles.save(name, 'application/json', utf8.encode(json));
  }
  try {
    if (kIsWeb) {
      // No save dialog or share sheet in a browser (getSaveLocation is not
      // implemented there): the browser downloads the file.
      await XFile.fromData(
        utf8.encode(json),
        mimeType: 'application/json',
        name: name,
      ).saveTo(name);
      return true;
    }
    if (!PlatformCaps.supportsShareSheet) {
      final location = await getSaveLocation(
        acceptedTypeGroups: [_backupTypeGroup],
        suggestedName: name,
      );
      if (location == null) return null;
      var path = location.path;
      if (!path.toLowerCase().endsWith('.json')) path = '$path.json';
      await File(path).writeAsString(json, flush: true);
      return true;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsString(json, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        sharePositionOrigin: shareOrigin,
      ),
    );
    return switch (result.status) {
      ShareResultStatus.success => true,
      ShareResultStatus.dismissed => null,
      // Platforms that cannot tell: the sheet did open with the file.
      ShareResultStatus.unavailable => true,
    };
  } catch (_) {
    return false;
  }
}

/// Lets the user pick a backup file and returns its text, or null when they
/// cancel.
Future<String?> pickBackupFile() async {
  final Uint8List? bytes;
  try {
    bytes = await DeviceFiles.pick(
      _backupTypeGroup,
      maxBytes: AppBackup.maxBytes,
    );
  } on DeviceFileException catch (e) {
    throw BackupException(switch (e.problem) {
      DeviceFileProblem.tooLarge => BackupProblem.tooLarge,
      DeviceFileProblem.unreadable => BackupProblem.unreadable,
    });
  }
  if (bytes == null) return null;
  // Not `readAsString`-style Latin-1: backups are UTF-8.
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw const BackupException(BackupProblem.notABackup);
  }
}

// Messengers and mail apps often label a saved .json as plain text or
// bytes; the content is checked on restore anyway.
const _backupTypeGroup = XTypeGroup(
  label: 'Dondurma backup',
  extensions: ['json'],
  mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'],
  uniformTypeIdentifiers: ['public.json', 'public.plain-text'],
);
