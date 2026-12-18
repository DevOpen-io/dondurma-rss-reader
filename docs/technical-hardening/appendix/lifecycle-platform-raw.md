> **Ham denetim notu (İngilizce).** Bu dosya çalışma sırasında yapılan salt-okunur bir alt denetimin ham çıktısıdır. Satır numaraları `f26d86e`–`20d7a7b` dönemine aittir; sonraki commit'lerde kaymış olabilir. Doğrulama durumu ve karar için [FINDINGS.md](../FINDINGS.md) esas alınır; burada PLAUSIBLE işaretli maddeler yeniden üretilmemiştir. Metindeki scratch repro yolları oturuma özeldir ve kalıcı değildir.

# Lifecycle / concurrency + platform audit

Branch `feat/technical-hardening`. **All file:line citations are pinned to commit `f26d86e`.** The working tree moved during the audit: HEAD became `20d7a7b` ("share fetch-metadata persistence"), and `feed_provider.dart` and `background_fetch_service.dart` shifted. Read with `git show f26d86e:<path>`.

No repo files were edited and git was not mutated. Experiments ran in a `git archive f26d86e` snapshot at `/tmp/claude-1000/s/212307928129/scratchpad/lifecycle/repo` (`flutter pub get --offline`). No app window was launched.

Tags:
- **CONFIRMED-EXEC**: reproduced by running code.
- **CONFIRMED-READ**: the code path is unambiguous from the source.
- **PLAUSIBLE**: impact or trigger not verified.

---

## 0. Executive summary

| # | Finding | Sev | Tag |
|---|---|---|---|
| A1 | `_performRefresh` sets `_isLoading = true` (feed_provider.dart:1582) and then calls `beginWork()` (:1592) outside any try. `LifecycleResetPending`/`TimeoutException` leave the spinner stuck. The error escapes as an unhandled async error from the unawaited `refreshAll()` call sites (:469, :570, :612, timer :649). | P2 | CONFIRMED-EXEC |
| A2 | `installAppLifecycleGate` swallows every open error (app_lifecycle_gate.dart:22-28), including a 10 s mutex **TimeoutException** and a corrupt journal. The isolate then runs **ungated for its whole life**, with only a `debugPrint`. What is lost: journaled/recoverable reset, and the observation-claim fence (ticket-only, so old bg claims resurrect history: P0-B class). The record/cache epoch fences still hold for records, media and the snapshot. | P2 | CONFIRMED-READ (trigger PLAUSIBLE) |
| A3 | `AppResetService.run`: a `beginReset` timeout or journal error returns `false` with no journal (app_reset_service.dart:43-61). settings_screen.dart:1076-1087 has already run `discardStateForReset` and then still runs `bookmarks.factoryReset()` and `settings.factoryReset()`. The result is a partial erase that is not resumable at restart: the subscriptions key, cache, records, history and media survive, and `reloadAfterReset` (subscription_provider.dart:620-626) reloads the surviving subscriptions. | P2 | Path CONFIRMED-READ; trigger PLAUSIBLE (needs the mutex held >10 s) |
| A4 | `didChangeAppLifecycleState(detached)` calls `StorageOwner.releaseUi()` (main.dart:333) and then still writes Hive via `flushReadStates()` (:348). So the UI gives up ownership before its last write. | P3 | CONFIRMED-READ, impact PLAUSIBLE |
| A5 | Background isolate: the Hive open plus `AppResetService.recover` (Hive `clear()`) run before any `uiAppeared` check (background_fetch_service.dart:40-49). There is a handOff/claim TOCTOU (storage_owner.dart:31-50 vs 88-93, 116-125). Also, a live UI that fails to ack within 3 s gets its name **removed** (storage_owner.dart:98-104), so `uiAppeared` stays false and the task writes Hive beside the live UI until the next `resumed`. | P3 | PLAUSIBLE |
| A8 | `_applyNewSubscriptionResult` has no `_resetGeneration` recheck after `await claimFeedBatch` (feed_provider.dart:1466-1489). A reset landing during the claim still gets the `feedErrors` put (:1484), plus a `_saveCachedItems()` whose fence is captured *after* the reset, so it passes (:1488 → :1928). The impact is small: `_items` was cleared in place, so the write is near-empty. | P3 | CONFIRMED-READ |
| A6 | `wipeFeedStorage` ignores `deleteAllManaged()` failures (app_reset_service.dart:105; article_media_store.dart:210-228 swallows `FileSystemException`). The stage is acknowledged while media bytes remain. Image caches (`ImageCacheService`/flutter_cache_manager) are never cleared by factory reset. | P3 (privacy) | CONFIRMED-READ |
| A7 | Sidecar file locks steal by **wall-clock age** (observed_article_persistence_io.dart:27, 164-166, 192-207). A forward clock jump over 2 min during a held lock lets a contender steal a live lock. | P3 | PLAUSIBLE |
| B1 | **Desktop multi-instance.** Linux uses `G_APPLICATION_NON_UNIQUE` (linux/runner/my_application.cc:146-147); Windows has no mutex (windows/runner/main.cpp). The only guard is hive_ce 2.19.3 `lockRaf.lock()`. A second process fails `Hive.openBox` with `FileSystemException: lock failed (errno 11)` at main.dart:71, before `runApp`. Both runners show the window only on first frame, so the 2nd instance likely lingers as an invisible process. | P2 | Lock CONFIRMED-EXEC (Linux, 2 dart processes); UX PLAUSIBLE |
| B2 | 22 desktop widget tests pass vacuously: `if (!PlatformCaps.isDesktop) return;` with no platform variant. This includes "no overflow at minimum window size" and all Escape/Focus-mode keyboard tests. | P2 (test debt) | CONFIRMED-EXEC (instrumented run) |
| B3 | The desktop `CallbackShortcuts` (Ctrl/Cmd+R/F/N/,) only fire while primary focus is inside the shell. Nothing autofocuses there (desktop_home_screen.dart:244-259; the only autofocus is `_EscapePopScope` :587). Shortcuts are inert after launch until the user clicks a focusable widget. No test sends these chords. | P3 | PLAUSIBLE (code CONFIRMED-READ) |
| B4 | Window restore: (a) when maximized, the maximized w/h is saved (desktop_window_service.dart:132-151), so un-maximize after restart returns a screen-sized window. (b) The 400 ms debounce is never flushed on exit; `dispose()` is never called. (c) Only the top-left corner is checked on-screen. | P3 | CONFIRMED-READ (visual effect PLAUSIBLE) |

---

## Part A — lifecycle

### A.0 Mechanism inventory (f26d86e)

**Gate API** (lib/services/lifecycle_gate.dart)
- `LifecycleGate` interface: :64-90.
- `publishInEra` maps stale / pending / timeout → `false`: :95-114.
- `MemoryLifecycleGate` (web): :118-228.

**Coordinator** (lib/services/lifecycle_coordinator.dart)
- `_locked`: polls `tryAcquire` every 5 ms, 10 s timeout, Zone non-reentrancy, `handle.close()` in `finally`: :180-231. The lock is released on exception (CONFIRMED-READ).
- Journal temp + rename + dir fsync: :233-249.
- `withPublication` checks the epoch under the lock: :321-333.
- `beginReset` / `performCleanupStage` / `completeReset` / `recoverPendingReset`: :335-443.
- Stage actions run **under** the publication mutex (:391). A slow stage, e.g. a large media wipe, blocks every other isolate; they time out at 10 s and fail closed.

**Native layer**
- native/lifecycle/lifecycle_mutex.c: POSIX `flock(LOCK_EX|LOCK_NB)` at :98-101; Windows `LockFileEx` with `FAIL_IMMEDIATELY` at :89-96. Close → unlock at :107-119. The Windows directory fsync is a no-op (:123-127), and the journal rename uses Dart `File.rename` (MoveFileEx without WRITE_THROUGH). Power-loss durability on Windows is therefore PLAUSIBLE-weak.
- hook/build.dart:7-18 compiles the mutex for every target. `-Wall -Wextra` is skipped on Windows.
- lib/services/lifecycle_mutex.dart:79-100: the `Finalizable` handle and the `NativeFinalizer` safety net.

**Entry and reset wiring**
- app_lifecycle_gate.dart:22-35 (see A2).
- AppResetService:
  - `run`: :28-62.
  - `appStages`: :66-74.
  - `recover`: :78-79.
  - `diskStages`: :82-87.
  - `wipeFeedStorage` (bump → clear → bump, then records/history/media): :92-109.

**StorageOwner** (one Hive writer per process; storage_owner.dart)
- `claimForUi` waits at most 10 s: :31-50.
- `handOffToUi`: :88-113.
- `enterBackground`: :116-125.
- `uiAppeared`: :135-137.

**Background pass** (background_fetch_service.dart)
- dispatcher: :35-60.
- ticket captured before inputs: :83-90.
- `publish` = `uiAppeared` check + `publishInEra`: :93-96.
- validators/backoff publish: :289-297.
- observation claim with ticket: :302-314.
- `_persistBgCache` reconcile is fenced by the record epoch captured pre-HTTP (:466-487). Its final put runs under publish with a cache-epoch and record-epoch recheck (:515-527).
- prep sweep gated by `publish(() async {})`: :381-382.

**Other stores and services**
- ObservedArticleStore claim: `withPublication(ticket, claim)`; a null ticket with a gate is rejected (observed_article_store.dart:87-99). The lock-file recheck happens inside (:112-116).
- Sidecar lock (`FileObservedArticlePersistence`, observed_article_persistence_io.dart):
  - exclusive create plus a guard dir.
  - 2 s timeout.
  - 2 min age steal: :79-128, :149-222.
  - Released in `finally` (:118-126); released on exception (CONFIRMED-READ).
- Preparation (article_preparation_service.dart):
  - `resetFence` / `_enqueueGuarded`: :159-184.
  - `_prepareArticle` / `_preparePending` capture the ticket, then the epoch before the snapshot: ~:486-536.
  - `_preparePiece`: HTTP outside the lock, then `publishInEra` re-reads record/generation/owners/epoch before `_media.put`: :685-722.
- Cleanup GC (article_cleanup_service.dart):
  - ticket: :83-93.
  - epoch fence: :99.
  - `collect()` re-reads references under the gate: :180-207 (fixes E2).
- FeedProvider (feed_provider.dart):
  - `_resetGeneration` / `_cacheGeneration` guards.
  - `clearCache` bump/delete/bump + record `bumpEpoch`: :2030-2066.
  - `discardStateForReset`: :2103-2136.
  - save chain fenced at enqueue: :1924-1942.

### A.1 Concrete bugs

**A1 — stuck loading state and unhandled error when a reset is pending.** CONFIRMED-EXEC.

Code (feed_provider.dart):
```dart
1582    _isLoading = true;
1583    notifyListeners();
...
1592    final ticket = await _gate?.beginWork();   // throws LifecycleResetPending / TimeoutException
```
`refreshAll` (:1534-1570) catches the error, sets phase `failed` and rethrows. Nothing resets `_isLoading`. `finishReset()` (:2144-2150) does not reset it either.

Call sites that drop the rethrow as an unhandled async error:
- `update()` :469, :570.
- :612.
- the periodic timer :649.
- desktop Ctrl+R (`unawaited`, desktop_home_screen.dart:250).

When it triggers:
- (a) Any refresh that starts while a factory reset's stages run (the reset is pending from `beginReset` to `completeReset`, across all four stages). The periodic `_cacheTimer` is not cancelled by `discardStateForReset`.
- (b) For the rest of the session after a reset stage failed (`run` returns false and leaves the reset pending).
- (c) Mutex contention over 10 s.

Repro (executed, scratch `test/zz_audit_pending_gate_test.dart`):
1. Build `FeedProvider(gate: MemoryLifecycleGate())`, then `update(...)`.
2. Call `gate.beginReset(['feeds'])`, then `refreshAll()`.
3. Output: `error=LifecycleResetPending isLoading=true phase=RefreshPhase.failed`. Separately, the unawaited `refreshAll` from `update()` (:570) failed the test as an uncaught `LifecycleResetPending`.

Fix idea: move `beginWork` into the try/finally that clears `_isLoading`, or catch `LifecycleResetPending`/`TimeoutException` and treat the pass as skipped.

**A2 — silent permanent ungated mode.** CONFIRMED-READ; trigger PLAUSIBLE.

Code (app_lifecycle_gate.dart):
```dart
23  final LifecycleGate gate;
24  try {
25    gate = LifecycleGate.current ??= await openAppLifecycleGate();   // initialize() → _locked → 10 s timeout
26  } catch (error) {
27    debugPrint('Lifecycle gate unavailable, running ungated: $error');
28    return;
```
How it triggers:
- The UI starts while a background pass holds the mutex for more than 10 s. `claimForUi` already gave up after 10 s.
- Or the journal is corrupt or foreign. That case is persistent: ungated on every start, with no repair or UI signal.

What then runs ungated:
- `LifecycleGate.current` stays null.
- `FeedProvider._gate`, `ArticlePreparationService`, `ArticleCleanupService` and `ObservedArticleStore` (all `gate ?? LifecycleGate.current`) run ungated.
- `AppResetService.run(null, …)` (settings_screen.dart:1077) runs without a journal.
- A gated background isolate then never sees an epoch change, so its ticket passes after the reset.
- Re-rated after checking the remaining fences:
  - **Still fenced:** bg record mutations (record epoch, record_store:605); bg media put (record-epoch recheck, prep:714); the bg snapshot put (cache + record epoch, bg:516-517). Bg Hive writes are also blocked by `uiAppeared` while the UI lives.
  - **Lost:** the observation claim, which is ticket-only (observed:87-99). An old bg claim lands after the wipe and re-creates history (P0-B class), so new-era articles stay "observed" and are never notified.
  - **Also lost:** bg validator/backoff/schedule writes (gate-only); journaled recovery of an interrupted reset.

Asymmetric case: the background ungated while the UI is gated. Same problem in reverse.

Repro: hold `publication.lock` from `test/support/lifecycle_worker.dart` in a child process for 12 s. Call `installAppLifecycleGate()` with path_provider mocked to that root. Assert `LifecycleGate.current == null`.

No test covers the ungated fallback: `grep installAppLifecycleGate test/` returns nothing. `openAppLifecycleGate` is used only at rss_lifecycle:347, 431. The only ungated test is durable_identity_followup_test:430, which uses an explicitly null gate.

**A3 — non-journaled partial reset on mutex timeout.** CONFIRMED-READ.

- app_reset_service.dart:47 `beginReset` throws `TimeoutException`. The catch at :58-61 returns `false`. No journal intent exists, so restart recovery does nothing.
- settings_screen.dart:1076-1087 still runs:
  - `bookmarks.factoryReset()` → `box.clear()`.
  - `subs.reloadAfterReset()`.
  - `feeds.finishReset()`.
  - `settings.factoryReset()`.
- `discardStateForReset` already wiped FeedProvider memory and fenced prep.
- **Survives on disk:** subscriptions, cachedItemsJson, records, observation history, media.
- The user sees `factoryResetPartialError` and lands on onboarding. `subs.reloadAfterReset()` reloads the surviving subscriptions from the box (subscription_provider.dart:620-626 → `_loadSubscriptions` :114). `SettingsProvider.factoryReset` is just `_box.clear()` (settings_provider.dart:642-645).
- **Trigger (PLAUSIBLE):** a bg pass hands off to a live UI, so during a UI reset the realistic holder is a bg pass that started before the UI claimed storage and is still publishing. A single publication rarely lasts 10 s. A `LifecycleJournalException` from `beginReset` takes the same path.

Repro: the A2 child-process holder plus `AppResetService.run(coordinator, appStages)`. Assert the journal has `resetSequence == 0` and `feeds['subscriptions'] != null`.

**A4 — ownership released before last write.** CONFIRMED-READ; impact PLAUSIBLE.

main.dart:331-350: on `detached`, `StorageOwner.releaseUi()` (:333) runs first. Then the `else` branch runs `unawaited(feed.flushReadStates())` (:348), a Hive put. A WorkManager task arriving in that window sees no UI name and opens the boxes itself. Low impact if the isolate dies right after detach (the usual Android case).

**A5 — background Hive writes before the `uiAppeared` guard; claim/handoff TOCTOU.** PLAUSIBLE.

Interleaving:
1. BG `handOffToUi` looks up `uiName` → null (storage_owner.dart:92).
2. UI `claimForUi` registers, looks up `backgroundName` → null (:35-40), and opens the boxes (main.dart:71-73).
3. BG `enterBackground` (:116-125) and opens the boxes (background_fetch_service.dart:42-47).
4. BG `installAppLifecycleGate` → `recover` → `Hive.box('bookmarks').clear()` etc. (app_reset_service.dart:82-87). Nothing checks `uiAppeared` here.

Normal passes are safe because every Hive write in `runBgFetch` goes through `publish` (:93-96). Only pending-reset recovery (and Hive open-time recovery truncation) can double-write.

A second check-then-act gap: `publish` checks `uiAppeared` before waiting up to 10 s for the gate.

Slow-ack eviction: `handOffToUi` removes `uiName` when the UI does not ack within 3 s (storage_owner.dart:98-104). The ack is sent synchronously in `_onUiMessage`, so this needs the UI event loop blocked for 3 s or more. From then on `uiAppeared` is false; the UI re-registers only on `resumed` (main.dart:339).

No test uses two real isolates on one real Hive box. storage_owner_test spawns an isolate only for `handOffToUi` messaging.

**A6 — reset leaves bytes behind.** CONFIRMED-READ.
- `deleteAllManaged` swallows per-file `FileSystemException`, and `wipeFeedStorage` ignores its count. Windows sharing violations make this realistic (PLAUSIBLE). GC later collects the orphans after the 2-min grace.
- No reset stage clears the flutter_cache_manager image caches (`ThumbnailCacheManager.instance` / `ArticleCacheManager.instance`, image_cache_service.dart:6-22). `grep -rn "emptyCache|removeFile" lib` finds nothing. Thumbnails of read articles survive a "factory reset".

**A7 — wall-clock lock steal.** PLAUSIBLE.

`staleLockAge = 2 min`, compared against `DateTime.now()` (observed_article_persistence_io.dart:164-166, 192-207). The lock token embeds the wall time. A forward clock jump (NTP, manual change) while a holder runs lets a contender delete a live lock. The displaced owner never re-verifies before `write`, so the result is a lost update to records or history.

Repro: inject the clock through a seam, acquire, advance 3 min, and contend from a second instance. Assert two concurrent writers.

The flock mutex has no such issue.

**A8 — missing reset recheck after an await in the add-feed apply.** CONFIRMED-READ; impact small.

`addFeed` checks `_resetGeneration` at :1402, then calls `_applyNewSubscriptionResult`. That function `await`s `claimFeedBatch` (:1466); with a gate, the claim waits on the publication mutex. Afterwards it does all of the following with no recheck:
- `_box.put('feedErrors', …)` (:1484).
- `notifyListeners`.
- `_saveCachedItems()` (:1488). Its enqueue-time fence reads the **post-reset** `_cacheGeneration`, so it passes.
- the widget update (:1489).

`_items` was cleared in place by `discardStateForReset`, so the snapshot is near-empty. The `feedErrors` key does come back in the wiped box. The existing test rss_lifecycle:2142 "factory reset during add-subscription voids the whole transaction" resets during the fetch, not during the claim.

Repro: a gate whose `withPublication` blocks on a Completer, then `factoryReset()`, then release. Assert `feeds['feedErrors'] == null`.

**Checked and not bugs (CONFIRMED-READ):**
- `_writeCachedItems` rechecks `_cacheGeneration` right before `putAll` (feed_provider.dart:1978, 2008, 2018), after every await.
- The `_performRefresh` tail rechecks `isCurrent()` after each await (:1761, 1777, 1786). The prep-sweep closure re-checks `_resetGeneration` before `_saveFeedBackoff` (:1809-1820).
- `_locked` always closes the handle.
- `runExclusive` releases the lock and guard in `finally`.
- The bg ticket is taken before input reads (:86 vs :106+).
- The prep piece publication re-reads epoch, generation and owners after HTTP, inside the gate (:698-716).
- GC re-reads references under the gate.
- clearCache bumps both the cache epoch and the record epoch before the strip.
- Lock order is lifecycle mutex → sidecar lock everywhere. `wipeAll` inside a stage takes only sidecar locks, so no nested gate.

### A.2 Concurrency test matrix

Column key: **RealFS** = temp dir with real Hive / sidecar files. **RealIso** = `Isolate.spawn`/`run` inside the test. **RealProc** = `Process.start` / kill.

The Real* columns come from per-file greps of `createTemp` / `Isolate.spawn|run` / `Process.start`, checked per test only for the cited ones. The gaps in pairs 2, 3 and 5 were derived from test **names**, not bodies, so treat them as PLAUSIBLE until confirmed.

#### 1. Foreground + background refresh

Protection:
- StorageOwner handoff (storage_owner.dart:31-113).
- bg `publish` `uiAppeared` guard (bg:93-96).
- Separate backoff/schedule slots (bg:291-296).
- Observation claim under gate + sidecar lock (observed:87-116).

Tests:
- storage_owner_test:32-97 (8 tests).
- rss_lifecycle_regression_test:1134 "a background pass that sees the app appear writes nothing".
- :1199 "background fetch rechecks cooldown after pacing and writes its own slot".
- :1242.
- observed_article_store_test:381, 395 "independent isolates allow exactly one claim".
- durable_identity_followup_test:409.

RealFS: yes. RealIso: yes (observed 395; storage_owner only for messaging). RealProc: no.

**Gaps:**
- No two-isolate test writing one Hive box.
- No race test for the A5 claim/handoff.
- No multi-engine test (#79 acknowledged in architecture.md).

#### 2. Refresh + bookmark mutation

Protection:
- Merge reads live bookmarks at apply time (feed_provider ~1611-1622).
- `claimCheck` inside the store lock (bookmark_provider.dart:325-353).
- Prep op queue + `resetFence` (prep:159-184).
- bg treats bookmarks as read-only and skips bookmark reconcile (bg:113-137, 488-492).

Tests:
- rss_lifecycle:532 "final merge uses bookmarks changed while a feed is blocked".
- :229.
- :2175.
- s5_cleanup_lifecycle_test:297, 317, 474, 505, 517, 542, 555, 566.
- incremental_refresh_scheduler_test:404.

RealFS: yes. RealIso: durable:409 only. RealProc: no.

**Gap:** no test of a bg reconcile racing a fg toggle on the *same* article.

#### 3. Bookmark removal + media download

Protection:
- The `_preparePiece` publication re-checks owners, generation and epoch before `_media.put` (prep:698-716).
- `_commitPiece` re-checks (:724-760).
- The strip is NOT under the lifecycle mutex, so an orphan file is possible; GC reclaims it.

Tests:
- durable:966 "media finishing after tombstone/revive cannot mark the new manifest ready".
- durable:684 (E) and :728 (E2).
- s5:474.
- s2:535.

RealFS: yes. RealIso/RealProc: no.

**Gap:** no test for "un-bookmark while a piece is in flight" (owners empty but not tombstoned). No test that the orphan file left by a strip between `put` and `_commitPiece` is collected.

#### 4. Factory reset + refresh / extraction / bg persistence

Protection:
- Ticket/epoch gate (coordinator:321-333).
- Journal (app_reset_service:28-62).
- `_resetGeneration` + `resetFence` (feed_provider:2103-2136).
- Record epoch (article_record_store.dart:512, 605, 840).
- Cache epoch bump/clear/bump (app_reset_service:92-101).

Tests:
- rss_lifecycle:327 (C: real loopback HTTP + `runBgFetch`, same isolate), :2108, :2142, :1303.
- durable:555 (A), :600 (B, real isolate), :653 (D), :777 (H), :805 (J), :867, :891, :933 (extraction after wipe), :1011.
- lifecycle_publication_test:82, 110.
- incremental_refresh_scheduler_test:183, 358, 386.
- release_readiness_regression_test:243, 359.
- settings_factory_reset_test:65 (widget, linux override).
- web_reset_test:19.
- memory_lifecycle_gate_test:7-58.

RealFS: yes. RealIso: B only. RealProc: no.

**Gaps:**
- A1: a refresh during a pending reset.
- A2: gate open timeout / corrupt journal leads to ungated mode.
- A3: `beginReset` timeout.
- No reset vs a real bg isolate holding the mutex.
- Extraction in a real bg isolate during reset.
- PLAUSIBLE: Bookmark, Subscription and Settings providers have no reset fence. Their memory is reloaded only after **all** stages, and the UI is not blocked during them. A toggle or edit in that window rewrites old lists to Hive between stages. The later `bookmarks.factoryReset()` / `settings.factoryReset()` re-clear their boxes, but subscription edits (`_saveSubscriptions`) are not re-cleared.
- A8 (reset during the add-feed claim await).

#### 5. Cache clear + article preparation

Protection:
- `_cacheGeneration`.
- Cache epoch bump/delete/bump.
- Record `bumpEpoch`.
- Strip on the save chain (feed_provider:2030-2066).
- Piece publication epoch recheck (prep:714).

Tests:
- rss_lifecycle:454, :495, :570.
- scheduler:312, 342, 386.
- s5:358, 373, 380, 403, 580.
- durable:891.

RealFS: yes. RealIso/RealProc: no.

**Gap:** a bg-isolate preparation sweep racing a fg `clearCache` in a real isolate.

#### 6. Shutdown + pending writes

Protection:
- Read marks: 1 s debounce, flushed on non-resumed state (main.dart:348) and `didRequestAppExit` (:325-327).
- `dispose` flush unawaited.
- Sidecar temp+rename (persistence_io:63-76).
- Media temp+rename (article_media_store:114-131).
- Journal temp+fsync (coordinator:233-249).

Tests:
- scheduler:247 "read marks are written in one batch".
- rss_lifecycle:1647.
- s2:84 "a failed write leaves no trace".
- archive_migration:151 "torn staging file … ignored".

RealFS: yes. RealIso/RealProc: no.

**Gaps:**
- No test of the MyApp lifecycle callbacks (`didRequestAppExit`, detached → releaseUi, A4).
- No test that `_saveCachedItems` or window bounds are flushed on exit.
- No kill-mid-Hive-write test.

#### 7. Multiple processes / instances

Protection:
- flock / LockFileEx mutex (C:85-103).
- Sidecar lock (persistence_io:79-222).
- hive_ce 2.19.3 `.lock` fcntl lock (storage_backend_vm.dart:111-114). The 2nd process gets `FileSystemException`.
- StorageOwner is process-local only.

Tests:
- lifecycle_coordinator_test:455 "separate process waits…", :485 SIGKILL, :396 (four isolates), :502.
- s2:271 "stale lock left by a killed writer is stolen", :304.
- release_readiness:439, 472, 506, 527.
- observed:395, 420, 459.

RealFS: yes. RealIso: yes. RealProc: coordinator only.

**Gaps:**
- No test of a 2nd app-instance startup (B1).
- No real-process test for the sidecar lock or Hive lock.
- No multi-engine test.
- Clock-jump steal (A7) untested.

#### 8. Crash during persistence / reset

Protection:
- Journal at-least-once stages (coordinator:372-395, 417-443).
- Temp+rename everywhere.
- Hive's own tail recovery.

Tests:
- lifecycle_coordinator_test:535 (process exit during cleanup), :576 (exit before rename), :485, :356, :701.
- app_reset_recovery_test:58, 84. These are a **simulated** crash: same process, same open Hive, coordinator re-instantiated, no kill.

RealFS: yes. RealIso: no. RealProc: coordinator only.

**Gaps:**
- No real kill during `AppResetService` stages over real Hive + sidecars (e.g. after `box.clear()`, before `records.wipeAll`).
- No restart with re-opened Hive.
- Stage idempotence over real stores is not exercised under replay.

#### 9. Interrupted migration

Protection:
- `_migrateHiveBoxes` copies, then deletes per key, then sets the flag last (main.dart:221-256). Idempotent by reading.
- Archive v1→v2 is migrated under the store lock.
- Legacy bookmark restore and read-id binding.

Tests:
- article_archive_migration_test:131, 151, 162, 208 (concurrent), 220 (bg isolate first access).
- durable:269 "interrupted restoration preserves snapshots and restart restores both", :317.

RealFS: yes. RealIso: archive:220. RealProc: no.

**Gaps:**
- **`_migrateHiveBoxes` has zero tests** (private in main.dart; `grep "_boxesMigrated|ice_cream_rss_reader/main.dart" test/` returns nothing).
- No process-kill migration test.
- No test that a reset recovery and a migration run in the correct order.

---

## Part B — platform

### B.1 Window sizing and restore

Native default sizes:
- Linux 1280×720 (my_application.cc:55).
- Windows 1280×720 at origin (10,10) (windows/runner/main.cpp:28-30).
- Dart `WindowOptions`: 1280×800, minimum **760×520** (desktop_window_service.dart:20-21, 41-47). Applied in `waitUntilReadyToShow` before `runApp` (main.dart:111-115).

Layout breakpoints: below 860 the mobile `HomeScreen` is used; below 1360 the explorer goes into a drawer (desktop_home_screen.dart:27-32). So 760-860 px renders the mobile UI on desktop.

Restore (desktop_window_service.dart):
- `_readSavedBounds` (:68-93) clamps the size to ≥ the minimum.
- `_isOnScreen` checks only the top-left point with a 48 px margin (:96-114). There is no clamp of the size to the current display.
- `_persistNow` (:132-151) stores the w/h from `getBounds()` even when maximized (B4a).
- Debounce of 400 ms (:153-159). `dispose()` (:177-180) is never called (grep). `didRequestAppExit` (main.dart:325) flushes only read marks (B4b).

Platform notes (PLAUSIBLE):
- Wayland ignores `setPosition`.
- macOS `MainFlutterWindow` has no hidden-at-launch override, so the nib frame may show before the bounds apply.
- Mixed-DPI logical/physical mismatch between screen_retriever and window_manager.

Tests: none. `grep DesktopWindowService|desktopWindowBounds test/` returns nothing. "no overflow at minimum window size" (desktop_layout_test:136) is vacuous.

### B.2 Keyboard shortcuts

- Bindings: Ctrl/Cmd+R refresh, Ctrl/Cmd+F search, Ctrl/Cmd+N add feed, Ctrl/Cmd+, settings, Esc (desktop_home_screen.dart:244-259). macOS uses meta via `useMetaShortcuts`.
- Arrow/Enter handling is in `DesktopArticleListPane._onListKey` (desktop_article_list.dart:126-151). Enter only marks the item read.
- `CallbackShortcuts` needs focus in its subtree, and there is no autofocus (B3).

Tests:
- Arrows: desktop_runtime_regressions_test:~140-170, which requests focus explicitly first. Real, linux variant.
- Escape tests: desktop_nav_selection_test:407, 418, 438, 470. **Vacuous.**
- Ctrl+R/F/N/, chords: no test anywhere.

### B.3 Multiple desktop instances writing Hive (B1)

**Is it prevented?** Only incidentally:
- Linux: `G_APPLICATION_NON_UNIQUE`.
- Windows: no named mutex / `FindWindow` handoff.
- macOS: LaunchServices keeps a single instance unless `open -n`.
- `StorageOwner` uses `IsolateNameServer`, which is per-process and useless across processes.

**How it is actually stopped:** hive_ce 2.19.3 `StorageBackendVm.initialize` opens `<box>.lock` with `FileMode.write`, writes props, then calls `lockRaf.lock()`. That is a nonblocking exclusive lock (fcntl on POSIX; LockFileEx on Windows, PLAUSIBLE).

Executed (scratch `tool/audit/hive_two.dart`, two `dart run` processes on one dir):
```
OPENED pid=2308370
FAILED pid=2308482: FileSystemException: lock failed, path = '.../settings.lock' (OS Error: Resource temporarily unavailable, errno = 11)
```

So two instances can never both write Hive. But the 2nd instance throws inside `main()` at main.dart:71, after `windowManager.ensureInitialized()` and before `runApp`.

Linux shows the window only on the first frame (my_application.cc:18-20, 70-74); Windows likewise (`SetNextFrameCallback(Show)`, flutter_window.cpp:30-32). The 2nd process therefore most likely stays alive with no visible window and no message (PLAUSIBLE; not launched per instructions). Repeated launcher clicks accumulate such processes.

Recommendation: a real single-instance handoff, which also sets up tray and background-after-exit:
- Linux: drop `NON_UNIQUE` and handle `activate` / `command-line` in the primary.
- Windows: named mutex + `FindWindow`/`SetForegroundWindow` or a pipe.
- Also catch the `openBox` failure and show a message or exit.

### B.4 PlatformCaps fallbacks and coverage

PlatformCaps (lib/utils/platform_caps.dart:29-65):
- `supportsBackgroundScheduler`, `supportsHomeWidget`: Android/iOS only.
- `supportsEmbeddedWebView`: Android/iOS/macOS. Windows/Linux use the external browser.
- `supportsShareSheet`: mobile. Desktop copies the link.
- `supportsSaveToDevice`: Android.
- `usesNotificationPermissionPrompt`, `supportsNotificationLaunchDetails`: Android/iOS/macOS.
- `useMetaShortcuts`: macOS.
- `ArticleSpeech.supported` excludes Linux (article_speech.dart:162-166).

Covered by override-based tests (not vacuous):
- article_speech_test:346-355: TTS capability matrix, all 5 platforms.
- app_icon_test, app_icon_picker_test: per-platform icon behaviour.
- app_backup_file_test:81: linux save dialog.
- settings_export_test:145: linux.
- settings_factory_reset_test:68: linux.
- desktop_runtime_regressions_test: 6 linux-variant tests.

Not covered:
- No direct PlatformCaps unit test.
- No test of the InAppBrowser → external fallback on Windows/Linux.
- No test of `main()` gating (Workmanager/HomeWidget/AdBlock skipped on desktop).
- No test of the notification init/permission branch per platform.
- No desktop `syncBackground` hidden-toggle test, apart from the backup note.

**Vacuous tests: 22** (verified by instrumenting the guards and running; every one printed `VACUOUS`, the suite reported "All tests passed!" 37/37):
- desktop_layout_test (8): :74 renders three panes, :89, :101, :124, :136 *no overflow at minimum window size*, :147 continuous resize, :169 text scaling, :185.
- desktop_nav_selection_test (12): :126, :142, :161, :173, :194, :215, :246, :407 Escape no-op, :418 Escape pops Settings, :438 Focus Read Mode + Escape, :470, :488.
- desktop_reader_width_test (2): :94, :140. The `variant: linux` at :137 belongs to a different test.

The 6 guards in desktop_runtime_regressions_test (:177, 198, 347, 369, 401, 448) are **not** vacuous (`desktopTest` uses `TargetPlatformVariant.only(linux)`, :56-61). Fix: add `variant: TargetPlatformVariant.only(TargetPlatform.linux)` (or `.desktop()`) and drop the guard.

### B.5 Feasibility notes (short; all PLAUSIBLE unless noted)

**Desktop system tray**
- Deps: `tray_manager` or `system_tray`. Linux needs `libayatana-appindicator3`; GNOME needs the AppIndicator extension.
- Requires keep-alive on close: today `applicationShouldTerminateAfterLastWindowClosed` returns true (macos/Runner/AppDelegate.swift) and Windows uses `SetQuitOnClose(true)`.
- Requires the single-instance handoff (B3), because the second launch currently dies on the Hive lock.
- Permissions: none (macOS sandbox OK).
- Privacy: a resident process keeps polling. A visible state and a quit entry are needed.
- Binary: under 1 MB, plus the Linux system library (AppImage must bundle or require it).

**Background refresh after exit**
- Needs an OS scheduler: Windows Task Scheduler, a systemd user timer, a macOS LaunchAgent. Workmanager does not exist on desktop.
- The headless runner would collide with a running UI on the Hive lock (B3). It must treat "lock failed" as "UI owns storage, skip", or hand off over IPC.
- The lifecycle mutex already works cross-process (coordinator tests :455/:485).
- Permissions: macOS LaunchAgent / Login Items needs `SMAppService` (macOS 13+) and user approval. Windows/Linux need none. The macOS sandbox constrains helper launch.
- Privacy: an autostart entry is persistent and must be removable on uninstall or toggle.
- Binary: about 0 if the same executable gets a `--background` flag.
- The alternative is tray keep-alive with the existing in-process timer, which is far cheaper.

**Windows/Linux embedded WebView**
- Windows: `webview_windows` or `flutter_inappwebview` 6.x (WebView2). It needs the Evergreen runtime (Win11 has it; Win10 may need the bootstrapper, ~2 MB, or installer logic).
- Linux: no `webview_flutter` implementation. Options are WebKitGTK (`webkit2gtk-4.1`, a large system dependency) or a separate-window `desktop_webview_window`.
- Privacy: a persistent profile directory. Factory reset currently clears cookies only on android/ios/macos (settings_screen.dart:1104-1109), so a new profile needs wiping too.
- AdBlock (`adblocker_webview`) is not available there.
- Permissions: none.
- Binary: about 1-3 MB plugin on Windows; WebKitGTK is about 50 MB+ if bundled in an AppImage.

**Desktop notifications**
- Already wired: Linux settings, and Windows AUMID `io.devopen.dondurma` + GUID (notification_service.dart:51-60).
- The Windows unpackaged toast needs a Start-menu shortcut carrying the AUMID for activation/tap. Installer check needed.
- Tap deep-link on Linux/Windows unverified (desktop-compatibility.md). `supportsNotificationLaunchDetails` is false there, so a cold-start tap is lost.
- Notifications only fire while the app runs (no bg after exit).
- Deps: already present, so no binary change.
- Permissions: macOS prompt (already requested); Windows/Linux none.
- Privacy: titles show on the lock screen. Consider an option to hide content.

**iOS share extension**
- Needs a new App Extension target and the existing App Group `group.io.devopen.dondurma`. The extension has a ~120 MB memory cap; binary cost small.
- It must **not** open Hive. It is a separate process: hive lock contention, and per the B3 experiment the 2nd opener fails. Write the URL to App-Group UserDefaults or a file; the app picks it up on launch/resume (mirrors Android `SharedLinks`).
- Permissions: no new usage strings.
- Privacy: shared URLs stay in the App Group until consumed, so clear them after reading.
- Binary: about 0.5-1 MB for the extension.

**TTS reliability**
- `flutter_tts` 4.2.5. Supported Android/iOS/macOS/Windows; Linux hidden (article_speech.dart:162-166; tested :346-355). iOS uses the playback category plus the `audio` bg mode.
- Only the Android emulator is verified (architecture.md). Engine or voice availability varies (Android needs a TTS engine plus the manifest `<queries>`). Windows SAPI/WinRT voices depend on language packs.
- Risks: long-article chunking and interruption by audio focus/calls. Device QA needed; there is no automated platform test beyond capability gating.
- Deps: present, so no binary change.
- Permissions: none (Android `<queries>` already added).
- Privacy: on-device engines, though some Android engines may send text to the network (engine-dependent).

---

## Experiments run (scratch only)

1. `tool/audit/hive_two.dart`: two processes on one Hive dir → 2nd `lock failed errno 11` (B1).
2. `test/zz_audit_pending_gate_test.dart`: pending reset + `refreshAll` → `isLoading=true`, `phase=failed`, plus an uncaught `LifecycleResetPending` from the `update()`-triggered unawaited `refreshAll` (A1).
3. Guards instrumented in 4 desktop test files and run → 22 `VACUOUS` prints, 37/37 pass (B2).
