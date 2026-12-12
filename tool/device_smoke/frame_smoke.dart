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
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:math';
import 'dart:ui' show FramePhase;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:ice_cream_rss_reader/main.dart' as app;
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/router/app_router.dart';
import 'package:path_provider/path_provider.dart';

const _feeds = 5;
const _perFeed = 200;

/// Durable archive size; `--dart-define=FRAME_SMOKE_ARCHIVE=<n>`.
const _archive = int.fromEnvironment('FRAME_SMOKE_ARCHIVE');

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
  // A durable archive of [_archive] articles (journal v3 snapshot): what a
  // long-time user's offline collection looks like. An indexed build
  // migrates it on first use.
  final archive = File('${feeds.path}.article-archive.v3.json');
  if (_archive > 0 && !archive.existsSync()) {
    final out = archive.openSync(mode: FileMode.write);
    out.writeStringSync('{"gen":1,"schema":2,"records":{');
    for (var i = 0; i < _archive; i++) {
      if (i > 0) out.writeStringSync(',');
      final feed = _feedUrl(i % _feeds);
      out.writeStringSync(
        '${jsonEncode(jsonEncode([feed, 'arch-$i']))}:${jsonEncode({
          'id': 'arch-$i',
          'feedUrl': feed,
          'link': 'https://site.example/arch/$i',
          'title': 'Archived $i ${text(6)}',
          'body': '<p>${text(1600)}</p>',
          'bodyState': 'ready',
          'bodySource': 'extracted',
          'owners': [i.isEven ? 'bookmark' : 'tempCache'],
          'generation': 1,
        })}',
      );
    }
    out.writeStringSync('},"seen":{},"quarantine":{},"epoch":1}');
    out.closeSync();
    // The journal's empty log of generation 1 (a header frame).
    final header = utf8.encode('{"gen":1}');
    var hash = 0x811c9dc5;
    for (final b in header) {
      hash = ((hash ^ b) * 0x01000193) & 0xffffffff;
    }
    File('${archive.path}.log').writeAsBytesSync([
      0,
      0,
      0,
      header.length,
      (hash >> 24) & 0xff,
      (hash >> 16) & 0xff,
      (hash >> 8) & 0xff,
      hash & 0xff,
      ...header,
    ]);
  }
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

/// Moments in the run (Timeline clock, µs) the longest frames are matched
/// against (Phase 5 H): page loads, scroll passes.
final _marks = <(int, String)>[];
void _mark(String what) => _marks.add((Timeline.now, what));

/// The [n] longest frames: durations, when they started (ms after [t0]) and
/// the nearest mark before them.
List<Map<String, Object?>> _worst(
  List<FrameTiming> frames,
  int t0, {
  int n = 5,
}) {
  final top = List.of(frames)
    ..sort((a, b) => b.totalSpan.compareTo(a.totalSpan));
  return [
    for (final f in top.take(n))
      () {
        final at = f.timestampInMicroseconds(FramePhase.vsyncStart);
        (int, String)? before;
        for (final m in _marks) {
          if (m.$1 <= at + 1000) before = m;
        }
        return {
          'total_us': f.totalSpan.inMicroseconds,
          'build_us': f.buildDuration.inMicroseconds,
          'raster_us': f.rasterDuration.inMicroseconds,
          'vsync_overhead_us': f.vsyncOverhead.inMicroseconds,
          'at_ms': (at - t0) ~/ 1000,
          // Absolute (Timeline clock): matches VM service CPU samples.
          'vsync_us': at,
          'after_mark': before?.$2,
          'mark_to_frame_ms': before == null ? null : (at - before.$1) ~/ 1000,
        };
      }(),
  ];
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
  final scrollStart = Timeline.now;
  _marks.clear();
  var extent = position.maxScrollExtent;
  void onScroll() {
    if (position.maxScrollExtent != extent) {
      extent = position.maxScrollExtent;
      _mark('extent ${extent.round()}');
    }
  }

  position.addListener(onScroll);
  // Sustained: to the end of the list over and over (each end loads the
  // next page), then back up.
  var scrolled = 0.0;
  for (var pass = 0; pass < 12; pass++) {
    final from = position.pixels;
    final to = position.maxScrollExtent;
    if (to - from < 50) break;
    _mark('pass $pass');
    await position.animateTo(
      to,
      duration: Duration(milliseconds: ((to - from) / 4).round()),
      curve: Curves.linear,
    );
    scrolled += to - from;
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  result['scrolled_px'] = scrolled.round();
  result['list_extent_after_px'] = position.maxScrollExtent.round();
  await position.animateTo(
    0,
    duration: const Duration(seconds: 4),
    curve: Curves.easeOut,
  );
  result['rss_after_scroll_bytes'] = ProcessInfo.currentRss;
  result['max_rss_bytes'] = ProcessInfo.maxRss;
  await Future<void>.delayed(const Duration(milliseconds: 500));
  position.removeListener(onScroll);
  result['scroll_frames'] = _summary(frames);
  result['scroll_worst_frames'] = _worst(frames, scrollStart);

  // Open an archived (offline) article: its body comes from the durable
  // archive, not from the feed list.
  if (_archive > 0) {
    frames.clear();
    final archived = FeedItem(
      id: 'arch-2',
      siteName: 'Synthetic feed 2',
      title: 'Archived 2',
      description: '',
      link: 'https://site.example/arch/2',
      feedUrl: _feedUrl(2),
    );
    final opened = Stopwatch()..start();
    unawaited(
      appRouter.push(
        '/article',
        extra: {
          'items': [archived],
          'initialIndex': 0,
        },
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    result['offline_article_first_frame_ms'] = opened.elapsedMilliseconds;
    await Future<void>.delayed(const Duration(seconds: 2));
    result['offline_article_frames'] = _summary(frames);
    appRouter.pop();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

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
