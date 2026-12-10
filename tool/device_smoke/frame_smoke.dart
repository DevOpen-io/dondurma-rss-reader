// Frame timing of the real app on a device (Phase 3 addendum F): the app's
// own main() on synthetic data — 5 feeds × 200 cached articles, onboarding
// done, background sync off, feed URLs that refuse connections at once (no
// network traffic). Prints `FRAME_SMOKE_KV {json}` lines, then
// `FRAME_SMOKE done`, and stays idle.
//
//   flutter run --profile -t tool/device_smoke/frame_smoke.dart -d <device>
//
// Flutter FrameTiming (build = UI thread, raster = raster thread), not a
// timer probe. Emulator raster times come from a software renderer and are
// not device numbers.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:ice_cream_rss_reader/main.dart' as app;
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/router/app_router.dart';
import 'package:path_provider/path_provider.dart';

const _feeds = 5;
const _perFeed = 200;

String _feedUrl(int f) => 'http://127.0.0.1:9/feed$f.xml';

Future<void> _seed() async {
  await Hive.initFlutter();
  final settings = await Hive.openBox('settings');
  if (settings.get('frameSmokeSeeded') == true) return;
  final feeds = await Hive.openBox('feeds');
  await settings.putAll({
    'hasSeenOnboarding': true,
    'syncBackground': false,
    'frameSmokeSeeded': true,
  });
  final rnd = Random(7);
  const words = [
    'reader', 'offline', 'article', 'privacy', 'river', 'mountain', //
    'haber', 'şehir', 'güneş', 'yağmur', 'öğrenci', 'kütüphane',
  ];
  String text(int n) =>
      [for (var i = 0; i < n; i++) words[rnd.nextInt(words.length)]].join(' ');
  final start = DateTime.utc(2026, 12, 1);
  await feeds.putAll({
    'subscriptions': jsonEncode([
      for (var f = 0; f < _feeds; f++)
        {
          'url': _feedUrl(f),
          'name': 'Synthetic feed $f',
          'category': 'Synthetic',
          'notificationsEnabled': false,
          'excludedKeywords': <String>[],
        },
    ]),
    'cachedItemsJson': jsonEncode([
      for (var f = 0; f < _feeds; f++)
        for (var i = 0; i < _perFeed; i++)
          FeedItem(
            id: 'f$f-$i',
            siteName: 'Synthetic feed $f',
            title: 'Article $f-$i ${text(8)}',
            description: text(40),
            content: '<p>${text(600)}</p>',
            link: 'https://site$f.example/post/$i',
            pubDate: start.subtract(Duration(minutes: i * _feeds + f)),
            feedUrl: _feedUrl(f),
          ).toJson(),
    ]),
  });
}

Map<String, Object?> _summary(List<FrameTiming> frames) {
  if (frames.isEmpty) return {'frames': 0};
  List<int> sorted(Iterable<int> v) => v.toList()..sort();
  int q(List<int> s, double p) =>
      s[min(s.length - 1, max(0, (p * s.length).ceil() - 1))];
  final build = sorted(frames.map((f) => f.buildDuration.inMicroseconds));
  final raster = sorted(frames.map((f) => f.rasterDuration.inMicroseconds));
  final total = sorted(frames.map((f) => f.totalSpan.inMicroseconds));
  const budget = 16667; // 60 Hz
  return {
    'frames': frames.length,
    'build_p50_us': q(build, .5),
    'build_p90_us': q(build, .9),
    'build_p99_us': q(build, .99),
    'build_max_us': build.last,
    'build_over_budget': build.where((v) => v > budget).length,
    'raster_p50_us': q(raster, .5),
    'raster_p90_us': q(raster, .9),
    'raster_max_us': raster.last,
    'raster_over_budget': raster.where((v) => v > budget).length,
    'total_p50_us': q(total, .5),
    'total_p90_us': q(total, .9),
    'total_max_us': total.last,
  };
}

/// The longest vertical scrollable on screen with content to scroll.
ScrollableState? _feedList() {
  ScrollableState? best;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final s = e.state as ScrollableState;
      if (s.position.hasContentDimensions &&
          s.position.axis == Axis.vertical &&
          s.position.maxScrollExtent > 2000 &&
          (best == null ||
              s.position.maxScrollExtent > best!.position.maxScrollExtent)) {
        best = s;
      }
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return best;
}

Future<void> _run(Stopwatch sinceMain) async {
  final result = <String, Object?>{};
  final frames = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(frames.addAll);

  // First frame, then the first usable article list.
  await WidgetsBinding.instance.endOfFrame;
  result['first_frame_ms'] = sinceMain.elapsedMilliseconds;
  ScrollableState? list;
  while ((list = _feedList()) == null) {
    if (sinceMain.elapsed > const Duration(seconds: 30)) break;
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  result['list_usable_ms'] = sinceMain.elapsedMilliseconds;
  if (list == null) {
    result['error'] = 'no scrollable feed list found';
    return _print(result);
  }
  await Future<void>.delayed(const Duration(seconds: 2));
  result['startup_frames'] = _summary(frames);

  // Fling-like scroll through the list and back.
  frames.clear();
  final position = list.position;
  result['list_extent_px'] = position.maxScrollExtent.round();
  final target = min(position.maxScrollExtent, 40000.0);
  await position.animateTo(
    target,
    duration: const Duration(seconds: 6),
    curve: Curves.linear,
  );
  await position.animateTo(
    0,
    duration: const Duration(seconds: 3),
    curve: Curves.easeOut,
  );
  await Future<void>.delayed(const Duration(milliseconds: 500));
  result['scroll_frames'] = _summary(frames);

  // Open an article.
  frames.clear();
  final sw = Stopwatch()..start();
  final items = [
    for (var i = 0; i < 20; i++)
      FeedItem(
        id: 'f0-$i',
        siteName: 'Synthetic feed 0',
        title: 'Article 0-$i',
        description: 'd',
        content: '<p>${List.filled(600, 'word').join(' ')}</p>',
        link: 'https://site0.example/post/$i',
        feedUrl: _feedUrl(0),
      ),
  ];
  unawaited(
    appRouter.push('/article', extra: {'items': items, 'initialIndex': 0}),
  );
  await WidgetsBinding.instance.endOfFrame;
  result['article_first_frame_ms'] = sw.elapsedMilliseconds;
  await Future<void>.delayed(const Duration(seconds: 2));
  result['article_frames'] = _summary(frames);
  _print(result);
}

void _print(Map<String, Object?> result) {
  for (final MapEntry(:key, :value) in result.entries) {
    debugPrint('FRAME_SMOKE_KV ${jsonEncode({key: value})}');
  }
  debugPrint('FRAME_SMOKE done');
}

/// Sizes of the app's files at launch — what a cold start has to read.
Future<Map<String, int>> _appFiles() async {
  final out = <String, int>{};
  for (final dir in [
    await getApplicationDocumentsDirectory(),
    await getApplicationSupportDirectory(),
  ]) {
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true)) {
      if (e is File) {
        out[e.path.substring(dir.parent.path.length)] = e.lengthSync();
      }
    }
  }
  return out;
}

Future<void> main() async {
  final sinceMain = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  final files = await _appFiles();
  debugPrint('FRAME_SMOKE_KV ${jsonEncode({'files': files})}');
  await _seed();
  app.main();
  unawaited(
    _run(sinceMain).catchError((Object e, StackTrace s) {
      debugPrint('FRAME_SMOKE_KV ${jsonEncode({'error': '$e $s'})}');
      debugPrint('FRAME_SMOKE done');
    }),
  );
}
