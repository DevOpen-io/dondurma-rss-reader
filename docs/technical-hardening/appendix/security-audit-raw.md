> **Ham denetim notu (İngilizce).** Bu dosya çalışma sırasında yapılan salt-okunur bir alt denetimin ham çıktısıdır. Satır numaraları `f26d86e`–`20d7a7b` dönemine aittir; sonraki commit'lerde kaymış olabilir. Doğrulama durumu ve karar için [FINDINGS.md](../FINDINGS.md) esas alınır; burada PLAUSIBLE işaretli maddeler yeniden üretilmemiştir. Metindeki scratch repro yolları oturuma özeldir ve kalıcı değildir.

# Security audit — dondurma-rss-reader (branch feat/technical-hardening, HEAD f26d86e)

Read-only audit. No repo files edited. Scratch artifacts in this directory:
`redos.dart`, `xxe.dart`, `gnews_unbounded_test.dart`, `real_rule_test.dart`
(the two `*_test.dart` files run as `flutter test /tmp/.../<file>` from the repo root).

Threat model used: the attacker controls a feed / article page / image host the
user subscribes to or opens, or hands the user a file (OPML or backup) to
import. LAN, localhost and self-hosted feeds are legitimate and are not
treated as SSRF.

---

## Findings

### SEC-1 — ReDoS guard in keyword/regex filters is bypassable; rules run on the UI isolate (persistent freeze)
- **Severity:** MEDIUM (availability; needs a pathological rule — typed by the user, or arriving in an imported backup)
- **Evidence:** `lib/services/feed_list_filter.dart`
  - L150 `static final _nestedQuantifier = RegExp(r'\([^()]*[+*}][^()]*\)[+*{]');`
  - L171-176 `if (isRegex(text)) { ... if (_nestedQuantifier.hasMatch(source)) return null; pattern = RegExp(source, caseSensitive: false, unicode: true);`
  - L219-224 `matches` runs on up to 1000 chars of title AND description (both feed-controlled).
  - Callers are synchronous on the main isolate: `lib/providers/feed_provider.dart:1123` (`_rebuildUnreadCounts` → `KeywordExcluder`) and `applyFeedFilters` (`feed_list_filter.dart:9`, keyword step at L53-62).
  - Backup restore accepts any string list for `globalExcludedKeywords` / `globalReadKeywords` (`lib/providers/settings_provider.dart:288-289` `_isStringList`) and per-feed `excludedKeywords`/`onlyKeywords` (`lib/services/app_backup.dart:180-181`), so rules travel inside backup files.
- **Exploit/failure:** the guard only recognises a quantified group whose body has no parentheses. Wrapping the inner group, or using overlapping alternation, passes the guard:
  - `/((a+))+$/`, `/(?:(a+))+$/`, `/(a|aa)+$/`, `/(\w|\d)+$/`.
  A feed item whose title is ~30-40 matching chars followed by a non-matching char hangs the UI isolate for tens of seconds per item (exponential growth; one more char roughly doubles it). Because the rule is persisted and re-evaluated on every unread-count rebuild, the app freezes on every start until data is cleared. A feed author who guesses or sees a user's (innocently written) overlapping-alternation rule can trigger it with crafted titles; a shared "backup" can plant the rule directly.
- **Verified:** YES — `redos.dart` replicates `_parse`'s guard + compile verbatim and runs on Dart VM:
  ```
  BLOCKED  (a+)+$
  ALLOWED  ((a+))+$    input=29ch  36439 ms
  ALLOWED  (?:(a+))+$  input=29ch  29668 ms
  ALLOWED  (a|aa)+$    input=41ch  67493 ms
  ALLOWED  (\w|\d)+$   input=31ch  62652 ms
  ```
  Re-confirmed on the REAL class (`real_rule_test.dart`, `KeywordRule.tryParse` + `matches`): `/(a+)+$/` REJECTED; `/((a+))+$/` ACCEPTED, 24-char title → 4906 ms; `/(a|aa)+$/` ACCEPTED, 32-char title → 2063 ms.
- **Minimal fix:** a syntactic blacklist cannot be complete. Options (pick one): (a) run user regex matching in a `compute`/long-lived isolate with a hard per-pass timeout and drop/disable the rule on timeout; (b) restrict "regex" rules to a safe subset (no groups with quantifiers at all, i.e. reject `\)[+*?{]`), keeping plain keywords unaffected; (c) at minimum reject any quantified group (`\)[+*{]` anywhere) and quantified alternation, and lower `_maxText` for regex rules (e.g. 300). Add regression tests with the four bypass patterns above.

### SEC-2 — Google News "redirect stub" path: host not checked, POST response read unbounded
- **Severity:** MEDIUM if full text is enabled (opt-in: `autoFullText` default false, or per-feed full text) because it is then zero-click; otherwise LOW (needs the user to open the article with full text). App-only memory DoS by a malicious feed/article host; defeats the 8 MiB page cap.
- **Evidence:** `lib/services/full_text_extraction_service.dart`
  - L327: the stub branch triggers on path only: `_googleNewsArticlePath.hasMatch(Uri.parse(url).path)` with `RegExp(r'^/(rss/)?articles/')` (L458) — any host.
  - L498-500: `client.post(Uri.parse(url).resolve('/_/DotsSplashUi/data/batchexecute'), ...)` — `http.Client.post` buffers the whole body; only `.timeout(15s)` bounds it.
  - L516: `const LineSplitter().convert(response.body)` then `jsonDecode` per line.
- **Exploit:** article link `https://evil.example/articles/x` whose page contains `data-n-a-id="…" data-n-a-ts="1" data-n-a-sg="…"` (page itself under the 8 MiB cap). The app then POSTs to `evil.example/_/DotsSplashUi/data/batchexecute` and buffers whatever comes back for up to 15 s, then decodes it to a String and line-splits it (2-3x more memory). On a fast link that is hundreds of MB → OOM kill on phones. Trigger (traced by reading): article open with full text (`article_page_provider.dart:284`), AND zero-click via offline preparation — `article_preparation_service.dart:586` `await _extract(record.link)` runs in `preparePending` after each online refresh on unmetered networks (`feed_provider.dart:1776`) for the newest `offlineCacheLimit` (default 50) items whose feed has full text enabled (`feed_provider.dart:1960-1963` `fullTextFor`). An OOM kill before the failure is recorded would plausibly retry on the next refresh (crash loop — PLAUSIBLE, not tested on device). Also sends a POST to an arbitrary host (minor; the host already controls the link).
- **Verified:** YES — `gnews_unbounded_test.dart` (run with `flutter test` from repo root) against a local server on 127.0.0.1:
  `bytes server pushed into POST response before client stopped: 200 MiB (maxPageBytes=8 MiB)` (≈1 s).
- **Minimal fix:** (1) gate the stub branch on host: `Uri.parse(url).host == 'news.google.com'` (also check `target`'s path but that already exists); (2) send the POST through `sendBounded(client, http.Request('POST', …)..bodyFields = {...}, maxBytes: 256 * 1024, accept: (r) => r.statusCode == 200, timeout: 15s)` and decode the returned bytes.

### SEC-3 — Feed URLs (possibly carrying credentials/tokens) written to the device log in release builds
- **Severity:** LOW
- **Evidence:**
  - `lib/services/feed_refresh.dart:290` `debugPrint('Error fetching feed ${sub.url}: $e');`
  - `lib/services/background_fetch_service.dart:274` `debugPrint('[BG] fetch failed for ${sub.url}: $e');`
  - `lib/services/full_text_extraction_service.dart:405` `debugPrint('FullTextExtractionService error for $url: $e');`
  - `lib/providers/feed_provider.dart:1415` `debugPrint('Failed to add feed $url: $e');`
  - Checked: `debugPrint` is not reassigned anywhere in `lib/` (`grep -rn "debugPrint *=" lib` → no hits).
  - `$e` for `http.ClientException`/`SocketException` also embeds the URI.
- **Scenario:** self-hosted/private feeds commonly use `https://user:pass@host/feed` or `?token=…` (FreshRSS, Miniflux, private podcast feeds). `debugPrint` is NOT stripped in release; on Android it goes to logcat (`flutter` tag), on desktop to stdout. Readable via `adb logcat`, bug-report zips, or desktop log capture → credential leak to whoever gets logs.
- **Verified:** from reading (debugPrint release behaviour is documented Flutter behaviour).
- **Minimal fix:** a tiny `redactUrl(String)` helper that drops `userInfo` and the query string (`Uri.parse(u).replace(userInfo: '', query: '')`, fallback to host only) and use it in these four sites; or wrap the logs in `if (kDebugMode)`.

### SEC-4 — OPML import does not validate feed URL scheme/host (backup import does)
- **Severity:** INFORMATIONAL (no exploit found)
- **Evidence:** `lib/services/opml_service.dart:108-118, 130-140` accept any non-empty `xmlUrl`; contrast `lib/services/app_backup.dart:167-172` which requires http(s) + non-empty host.
- **Scenario:** an OPML with `xmlUrl="file:///…"` / `javascript:…` creates a subscription. Impact is nil today because every fetch path rejects non-http (`feed_service.dart:286-289`) and every link-open path forces `https://` (`in_app_browser.dart:438-441`), but it is a latent footgun and leaves junk subscriptions with permanent errors.
- **Verified:** from reading.
- **Minimal fix:** reuse the backup's `http/https && host.isNotEmpty` check in `parseOpml`.

### SEC-5 — Suggested-feeds download unbounded and without timeout
- **Severity:** INFORMATIONAL
- **Evidence:** `lib/services/suggested_feeds_service.dart:21-25` `http.get(Uri.parse(url))` → `json.decode(response.body)`; URL is a fixed `raw.githubusercontent.com` path of the project repo.
- **Scenario:** only reachable if the project's GitHub repo/branch is compromised or via TLS MITM (not possible without a trusted CA). Hang without timeout on a stalled connection.
- **Fix:** `sendBounded(..., maxBytes: 1 MiB, timeout: 15s)`.

### SEC-6 — Android: default `allowBackup`, unencrypted Hive stores
- **Severity:** INFORMATIONAL
- **Evidence:** `android/app/src/main/AndroidManifest.xml` `<application>` has no `android:allowBackup`/`dataExtractionRules`. Feed URLs (possibly with credentials, see SEC-3) live in plain Hive boxes.
- **Scenario:** Google cloud backup copies subscriptions incl. embedded credentials. Low concern; matches typical RSS readers.
- **Fix (optional):** `dataExtractionRules` excluding nothing sensitive is fine; if credentialed URLs matter, exclude the subscriptions box or document it.

### SEC-7 — In-app browser "open external" launches the page-controlled current URL without a scheme check
- **Severity:** LOW (PLAUSIBLE; needs a user click)
- **Evidence:** `lib/widgets/in_app_browser.dart:161-172`
  ```dart
  currentUrl = await _standardController?.currentUrl() ?? widget.url;
  final uri = Uri.tryParse(currentUrl);
  if (uri != null) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  ```
  Used by both the app-bar and bottom-bar buttons (L281, L355). Only when ad-block is OFF (ad-block mode uses `widget.url`). The value is whatever the page navigated to; it bypasses `openArticleLink`'s https forcing.
- **Scenario:** a page navigates the WebView to a non-web scheme (custom app scheme, `smb:`, `ms-*:` on desktop, `intent:` on Android). If the platform WebView reports it as `currentUrl()`, the user's "open in browser" tap hands it to the OS handler (macOS `NSWorkspace`/Android `ACTION_VIEW`), launching another app with attacker data. Whether WebViews expose a failed unknown-scheme navigation as `currentUrl` was NOT tested.
- **Fix:** launch only if `uri.isScheme('http') || uri.isScheme('https')`, else fall back to `widget.url`.

### SEC-8 — `sharedUrl` trailing-punctuation strip is quadratic on text from the exported share target
- **Severity:** LOW
- **Evidence:** `lib/services/shared_links.dart` `sharedUrl`: `RegExp(r'https?://[^\s<>"]+')` then a `while` loop that per iteration runs `'('.allMatches(url)` + `')'.allMatches(url)` and `url.substring(0, url.length - 1)` — O(n²). Input is `EXTRA_TEXT` from `ShareActivity` (exported, any app may start it; `AndroidManifest.xml`); called at `lib/screens/home_screen.dart:93` on the UI isolate.
- **Scenario:** a share of `https://a` + `)` × 40 000 freezes the UI ~15 s (larger → minutes). Any installed app can send it without user interaction, bringing the app to front frozen. App-only nuisance DoS.
- **Verified:** YES (`real_rule_test.dart`): n=20 000 → 3473 ms, n=40 000 → 15461 ms.
- **Fix:** cap the matched URL length (e.g. 2048 chars, reject longer), or count parentheses once and trim with an index instead of re-scanning.

---

## Areas checked and found SAFE

| Area | Evidence |
|---|---|
| Link opening from article HTML / buttons | All article/feed link callers (`article_screen.dart:355,659,1045,1130`, `desktop_reader_pane.dart:169`, `desktop_article_list.dart:589`) go through `openArticleLink` (`lib/widgets/in_app_browser.dart:438-441`), which prefixes `https://` to anything not starting with `http://`/`https://` — `javascript:`, `intent:`, `file:` from feed data never reach `launchUrl`/WebView. Other `launchUrl`s are constant URIs (`app_drawer.dart:210,589`, `settings_screen.dart:820,833`). Exception: the WebView's "open external" button — see SEC-7. |
| flutter_html rendering | `article_screen.dart:1015` / `legacy_archive_screen.dart:103`: no iframe/video/script extensions; inline styles stripped (`_stripInlineStyles`); `onLinkTap` → `openArticleLink`. Legacy archive has no `onLinkTap` (links inert). |
| `file://` images in untrusted HTML | `_trustedLocalImage` (`article_screen.dart:930-941`) requires the src to be in the provider's own rewrite map AND match `^m_[0-9a-f]{16}$` with no `..` (`article_media_store.dart:64-78`); carousel uses the same filter (`article_screen.dart:1025`). Non-file srcs go to `CachedNetworkImage` (http only). |
| Media file naming / path traversal | Names are `m_` + 16 hex FNV-1a of the URL (`article_media_store.dart:86-97`); every read/verify/delete re-validates the name (L145-164, 231-240); temp names are app-generated. |
| Response size bounds (feeds) | `feed_service.dart:269-339, 389-425`: manual redirects (max 5, http/https only, validators dropped cross-origin), 8 MiB cap with subscription cancel, 20 s body deadline, 10 s header timeout. |
| Response size bounds (media / full text page) | `sendBounded` (`lib/utils/bounded_body.dart`) with `maxMediaBytes` 15 MiB, content-type `image/*` gate and declared-length gate (`article_preparation_service.dart:811-823`); `maxPageBytes` 8 MiB for article pages (`full_text_extraction_service.dart:439-454`). Only gap = SEC-2. |
| XML entity expansion / XXE | Verified with `xxe.dart` (xml + dart_rss from the project's package_config): billion-laughs internal entities and `SYSTEM "file:///etc/passwd"` are left as literal `&d;|&x;` — no expansion, no external fetch. |
| Backup import | `app_backup.dart` `_parse`: format/version check, typed casts inside try→`notABackup`, subscription URLs restricted to http(s) with host (L169); `FeedSubscription.fromJson` whitelists `refreshIntervalMinutes` against `refreshIntervals` (`feed_subscription.dart:101-102`); settings only through per-key validators (`settings_provider.dart:272-300`); category icon values are normalised to strings (`subscription_provider.dart:208`); non-UTF-8 file caught by the caller (`settings_screen.dart:1137-1145` catch-all → `notABackup`); restore requires a confirm sheet. Weaknesses: regex strings (SEC-1); no size cap on the picked file (`readAsBytes()` in `app_backup.dart` `pickBackupFile` and `opml_service.dart:211`) — user-picked local file, so INFORMATIONAL only. NOTE: `app_backup.dart` was modified on disk by someone else during this audit; this row reflects the version read at audit start. |
| OPML import parsing | `XmlDocument.parse` in try/catch, user-picked file; no entity expansion (see XXE row). |
| WebView / JS bridges | No `addJavaScriptChannel`/JS handlers in app or in `adblocker_webview-2.3.0`; no file-access settings changed; Android WebView debugging only `kDebugMode` (`adblocker_webview.dart`); injected scripts are the bundled `assets/js/darkreader.min.js` and constant strings — page data never interpolated into JS (adblock selectors are `jsonEncode`d). |
| Native FFI (`native/lifecycle/lifecycle_mutex.c`, `lib/services/lifecycle_mutex.dart`) | NUL-checked, length+1 malloc with explicit terminator, freed in `finally`; `open(... O_NOFOLLOW|O_CLOEXEC, 0600)`; `close()` detaches the NativeFinalizer before freeing and nulls the pointer (no double free); EINTR handled; built with `-Wall -Wextra`. |
| Vendored `packages/flutter_tts` | `diff -r` vs pub-cache `flutter_tts-4.2.5`: `lib/`, `android/`, `windows/` identical; iOS/macOS Swift differ only by the class rename; podspecs/Package.swift packaging only. |
| Android exported components | `ShareActivity` only stores text and opens the "Add feed" dialog (user confirms; `shared_links.dart`); widget `PendingIntent`s are explicit-component (`WidgetHelpers.kt`, mutable template is the documented collection-widget pattern); widget launch only opens a cached article by id (`main.dart:262-291`); Flutter deep linking disabled. |
| Notification tap payload | Payload is article JSON the app itself posted (`notification_service.dart:180`); no external injection path. |
| Regexes built from feed data | `feed_service.dart:552-559`: Atom prefix captured by `[A-Za-z_][\w.-]*` then interpolated unescaped — only `.` is a metachar (acts as wildcard), no quantifier/group injection, linear matching. Other dynamic `RegExp`s use constants or `RegExp.escape` (`feed_list_filter.dart:183`). `_dataAttr` (`full_text_extraction_service.dart:461`) interpolates constant names. |
| Redirect scheme abuse | Feed path refuses non-http redirect targets (`feed_service.dart:285-290`); Google News target restricted to http(s) (`full_text_extraction_service.dart:520-524`); package:http/HttpClient only speaks http(s). |

## Notes
- During the audit the working tree changed outside this audit's control: first `android/settings.gradle.kts` (AGP 9.3.1 → 9.3.2) and untracked `tool/benchmarks/` appeared, then later those were gone and `lib/providers/bookmark_provider.dart`, `lib/services/app_backup.dart`, `test/app_backup_test.dart` were modified, plus untracked `docs/technical-hardening/`. This audit wrote nothing in the repo (the scratch test was run as `flutter test /tmp/.../gnews_unbounded_test.dart` from the repo root); these are most likely another concurrent agent — worth confirming.
- Not a security issue but observed: Android manifest sets no `usesCleartextTraffic`/network-security-config and iOS has no ATS exception — the built-in WebView (Android WebView at targetSdk ≥ 28, WKWebView under ATS) will likely refuse plain-http LAN article pages even though feed fetching (dart:io) works; Custom Tabs / external browser are unaffected. PLAUSIBLE, not tested on device. Relevant to the "self-hosted must keep working" requirement.
