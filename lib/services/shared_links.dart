import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Links shared to the app from other apps through the Android share sheet
/// (#67). The home screen opens "Add feed" for each one; until it is shown
/// (onboarding, cold start) the link waits here.
abstract final class SharedLinks {
  static const _channel = MethodChannel('io.devopen.dondurma/share');

  /// The shared text waiting for the home screen; null when none.
  static final pending = ValueNotifier<String?>(null);

  /// Takes the text the app was opened with, then every text shared while
  /// it runs.
  static Future<void> listen() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') pending.value = call.arguments as String?;
    });
    final initial = await _channel.invokeMethod<String>('initialText');
    if (initial != null) pending.value = initial;
  }
}

/// The first http(s) address in shared [text] — a page title often comes
/// with it — without the punctuation that closes a sentence around it. A
/// closing parenthesis stays when the address opened one.
String? sharedUrl(String text) {
  final url = RegExp(r'https?://[^\s<>"]+').firstMatch(text)?.group(0);
  if (url == null) return null;
  // Counted once and kept current while trimming: recounting per trimmed
  // mark was quadratic in what another app chose to share.
  final opened = '('.allMatches(url).length;
  var closed = ')'.allMatches(url).length;
  var end = url.length;
  while (end > 0) {
    final last = url[end - 1];
    final unbalanced = last == ')' && opened < closed;
    if (!'.,;:!?]'.contains(last) && !unbalanced) break;
    if (last == ')') closed--;
    end--;
  }
  return url.substring(0, end);
}
