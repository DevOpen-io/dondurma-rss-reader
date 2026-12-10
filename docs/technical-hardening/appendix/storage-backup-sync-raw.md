> **Ham denetim notu (İngilizce).** Bu dosya çalışma sırasında yapılan salt-okunur bir alt denetimin ham çıktısıdır. Satır numaraları `f26d86e`–`20d7a7b` dönemine aittir; sonraki commit'lerde kaymış olabilir. Doğrulama durumu ve karar için [FINDINGS.md](../FINDINGS.md) esas alınır; burada PLAUSIBLE işaretli maddeler yeniden üretilmemiştir. Metindeki scratch repro yolları oturuma özeldir ve kalıcı değildir.

# Storage, Backup/Restore, Sync-Readiness Audit

Branch `feat/technical-hardening` (HEAD f26d86e). Read-only audit; no repo edits.
Repro harness (scratch only): `/tmp/claude-1000/s/212307928129/scratchpad/storage/repro/backup_repro_test.dart`
run with `flutter test <abs path>` from repo root (reuses `test/app_backup_test.dart` setup).

Legend: **VERIFIED** = read in code and/or reproduced; **PLAUSIBLE** = inferred, not measured.

Note: `lib/providers/feed_provider.dart` line numbers shifted during the audit (another agent
editing the tree concurrently); numbers below are from the latest grep. `git status` at end shows
`M android/settings.gradle.kts`, `?? docs/technical-hardening/`, `?? tool/benchmarks/` — not created
by this audit (scratch-only writes; flutter test does not touch those paths).

---

## Part A — Storage cost model

### A.1 Persistence primitive: `FileObservedArticlePersistence` (observed_article_persistence_io.dart)

Shared by `ArticleRecordStore` (`<feeds box>.article-archive.v2.json`) and `ObservedArticleStore`
(`<feeds box>.observed-articles.json`).

| Step | Evidence | Cost |
|---|---|---|
| `read()` | :58-61 `stateFile.readAsString()` | whole file, O(S) |
| `write()` | :64-76 temp file `writeAsString(flush: true)` then `rename` | whole file, O(S); fsync of temp file (flush) — **no parent-dir fsync** after rename (rename durability on power loss PLAUSIBLE gap on ext4/f2fs) |
| `runExclusive()` | :79-128 | per acquisition: mkdir guard candidate + write marker (flush) + rename dir (:130-147), `lockFile.create(exclusive)` + write token (flush) (:94-99); release: read+delete lock, delete marker, rmdir (:214-224, :175-187). ≈ 8–10 FS syscalls incl. 2 fsyncs, **paid even for no-op mutations** |
| Contention | :114-117 polls every 20 ms, `lockTimeout` 2 s, then returns `timeout` (fail-closed) | no in-process FIFO; concurrent callers in the same isolate busy-poll |

Lock scope: the lock is held across **all awaits inside `action`** — i.e. full file read, decode,
user update, `jsonEncode`, temp write + flush + rename. Nothing network-bound is held under it
(preparation parses HTML before the lock, article_preparation_service.dart:603-606 comment).

### A.2 `ArticleRecordStore` (article_record_store.dart)

State = one JSON doc `{schema, records{refKey→record}, seen{refKey→iso}, quarantine{}, epoch}` incl.
**full article bodies** (`body` field, extracted HTML) of every record.

Per single mutation (`mutate` :595-626, also `writeIfGeneration` :659-688, `recordFirstSeen`
:717-744, `deleteFirstSeen` :780-802, `bumpEpoch` :809-822):
1. lock (A.1)
2. `_stateForMutation` :424-428 → `_persistence.read()` — **whole file read** O(S)
3. `_decode` :441-448 — `raw != _decodedRaw` string compare O(S); `jsonDecode` only if bytes changed
   (cache, :435-436). Then `_copyState` :450-454 copies the three top-level maps — O(R).
4. `ArticleRecord.fromJson` of the one record.
5. If changed: `_writeState` :457-462 → **`jsonEncode` of entire state** O(S) + atomic temp/rename write.
   `identical(next, current)` skips the write (:610) but not steps 1-3.

Reads (`read` :500, `currentEpoch` :512, `firstSeen` :746) are lock-free but still read the whole
file + O(S) string compare + O(R) map copy each call.

Listing (`listRecords` :567-584, `listRecordsForGc` :529-562) decodes **every** record via
`ArticleRecord.fromJson` — O(R) object allocation each call (jsonDecode cached).

**UI isolate**: no `compute`/`Isolate.run` anywhere in the store — `jsonDecode` (:348) and
`jsonEncode` (:458) run on whichever isolate calls; in the foreground that is the UI isolate
(FeedProvider/BookmarkProvider own the `ArticlePreparationService`). VERIFIED by grep (only
compute users: feed_provider.dart:714/1978, feed_service.dart:234/348, full_text_extraction_service.dart:396).

**No batch API**: every public mutator is single-ref. Only bulk primitives are `listRecords`,
`listRecordsForGc`, `allFirstSeen` (:759, "one storage read for callers that sort many candidates") and
`wipeAll` (:840). VERIFIED.

**Tombstones are never purged**: `deleteRecord` (:710) has **no caller in lib/** (grep). Cleanup
tombstones ownerless records (article_cleanup_service.dart:140-155) and they stay forever.
Measured size of one tombstone entry ≈ **410 bytes** JSON (scratch `tomb.dart`). Every article
that ever enters and later leaves the temp cache becomes a permanent tombstone. Growth rate
(≈ articles/day entering top-N) and resulting size (tens of MB/yr) are PLAUSIBLE.

**`seen` map growth**: `recordFirstSeen` stamped for every dateless candidate before selection
(temp_cache_membership.dart:91-98, one locked full rewrite **per new dateless item**); only pruned
for tombstoned refs (article_cleanup_service.dart:213-223, the sole caller of `deleteFirstSeen`).
Stamps of dateless items that never got a record are never removed. VERIFIED (code), size impact PLAUSIBLE.

### A.3 Big-O per operation (R = records incl. tombstones, S = archive bytes, N = selected cache members, M = media pieces)

| Operation | Path | Cost |
|---|---|---|
| single read | `read` | O(S) IO + O(S) compare + O(R) copy |
| single insert/update | `mutate` | lock + O(S) read + O(R) copy + O(S) encode + O(S) write/fsync |
| no-op update | `mutate` returning `current` | lock + O(S) read + O(R) copy |
| reconcile (each save) | temp_cache_membership.dart:50-190 | `allFirstSeen` + `listRecords` O(R) decode; per new dateless item 1 full rewrite (:97); **per selected member** `registerArticle` (:165) → `read` (prep:365) + `mutate` (prep:382) = 2×O(S) IO + lock even when no-op; per dropped member 1 rewrite (:179). ⇒ **O(N·S)** per save |
| register new article | prep:329-457 | + `_provenDonor` (prep:460-478) → `listRecords()` **decodes all R records** ⇒ O(R) per new article |
| restore B bookmarks | bookmark_provider.dart:375-415 → `registerArticle` each | **O(B·(R+S))**: B donor scans + B full rewrites (quadratic-ish) |
| prepare one record | prep:560-683 | body commit 1 rewrite (prep:606); `read` (prep:652); per media piece: `read` (prep:705) + `currentEpoch` (prep:713) + `mutate` (prep:731) ⇒ **(M+1) full rewrites + ~3M full reads per article** |
| preparePending | prep:513-541 | `listRecords` O(R) + above per due record |
| cleanup sweep | article_cleanup_service.dart:69-233 | `listRecordsForGc` ×3 (:103,:168,:184) + **one `mutate` per live record** in bookmark reconcile (:115-131, lock + O(S) read each even if no-op) + one per ownerless record (:140) + `deleteFirstSeen` per tombstoned stamp (:219) ⇒ **O(R·S)** IO per sweep; sweep runs after **every** cache save (feed_provider.dart:1969 `sweepCleanup(...).ignore()`) |
| media reference lookup | article_media_store.dart:177-205 | builds referenced set O(Σmedia), lists whole pool dir O(files) + stat per orphan |
| status labels | article_status.dart:229-239 | `listRecordsForGc` O(R) + `media.verify` (exists + length stat) per ready media file |

### A.4 `ObservedArticleStore` (observed_article_store.dart)

- `claimFeedBatch` → `_claimFeedBatch` :102-185: lock (:112), whole read + `jsonDecode` (:113, **no decode cache**), `_prune` walks every feed's articles (:117, :222-235), whole `jsonEncode` + write (:171). Called **once per feed per refresh** (feed_refresh.dart:331, feed_provider.dart:1428, background_fetch_service.dart:296) ⇒ O(F·S_obs) per refresh. S_obs is bounded by 14-day retention × items/feed.
- Corrupt/foreign file → `_decodeState` (:204-220) silently returns empty and the next claim **overwrites** it (inconsistent with ArticleRecordStore's fail-closed policy; effect is only lost notification history + re-initialization, which is silent). VERIFIED code.
- Feed keys (`feedUrl\0epoch`) are never removed — articles map is pruned, key stays. Minor growth.

### A.5 `ArticleMediaStore` (article_media_store.dart)

- `put` :114-140: temp file `writeAsBytes(flush: true)` + rename; no lock (content-addressed by FNV-1a 64 of URL :86-97); same-URL races converge.
- `_dir()` :24-38 does `exists()` on every call (status reads call it per ready file).
- Hash collisions (64-bit FNV) would share a file between different URLs — PLAUSIBLE negligible.

### A.6 `TempCacheMembership` — see A.3 reconcile row. All awaits sequential; each await is a separate lock acquisition — no lock held across the whole pass (correctness relies on epoch fences + register queue).

### A.7 `StorageOwner` (storage_owner.dart)

- One Hive writer per process via `IsolateNameServer`. `claimForUi` waits max 10 s for a running background pass (:45-49), then **proceeds anyway** — if the bg pass is still running after 10 s, two isolates may write the same Hive boxes. Mitigated by `uiAppeared` check (:135-137) which the bg pass must poll. Whether every bg write site polls `uiAppeared` before each Hive write: PLAUSIBLE gap, not traced.
- `handOffToUi` (:88-113) holds the WorkManager task up to 8 min waiting for the UI-run pass.

### A.8 FeedProvider list snapshot (`feeds` box `cachedItemsJson`)

- Load: feed_provider.dart:699 `_box.get('cachedItemsJson')` (Hive keeps every value of a normal box **in memory** — the whole JSON string stays resident), `compute(_decodeCachedItems, …)` :714 (decode off-UI, but the decoded maps are **copied back** across isolates and `FeedItem.fromJson` — with `_decodeHtml`/`cleanExcerpt` regex work — runs on the UI isolate, :715).
- Save: `_writeCachedItems` :1923 → reconcile (:1948, A.3) → `items.map(toJson)` on UI → `compute(_encodeCachedItems, maps)` :1978 (maps copied into worker) → `_box.putAll` :1982 — whole snapshot string (all items ≤ 50/feed, `FeedService.maxItemsPerFeed` feed_service.dart:85, incl. `content` HTML) rewritten on every save.
- Background isolate writes the same key with plain `jsonEncode(maps)` (background_fetch_service.dart:513) — fine off-UI.
- Hive CE is an append log; default compaction (hive_ce-2.19.3 default_compaction_strategy.dart: >60 deleted entries and >15% ratio) ⇒ box file can hold several stale copies of the snapshot between compactions. PLAUSIBLE size impact.
- Bookmarks: `_saveBookmarkStates` bookmark_provider.dart:287-293 `jsonEncode` of **all** bookmarks on UI isolate per toggle, two separate puts (non-atomic pair).

### A.9 Concrete bottlenecks (ranked)

1. **Whole-archive rewrite per mutation with bodies inline** — article_record_store.dart:457-462 + :595-626. Each media piece commit (prep:731), body commit (prep:606), registration (prep:382), strip (tcm:179), tombstone (cleanup:140) = full `jsonEncode` + fsync'd write of a file containing every saved article body. Cost scales with total bookmarks+cache, not change size. VERIFIED structure; wall-time PLAUSIBLE (no benchmark run; `tool/benchmarks/` appeared from another agent).
2. **Per-member lock + full read on every cache save, even when nothing changed** — temp_cache_membership.dart:162-171 → prep:365 + :382; cleanup sweep per-record no-op mutates article_cleanup_service.dart:115-131. ⇒ O(N·S)+O(R·S) IO after every refresh, on the UI isolate.
3. **`_provenDonor` full decode per new registration** — prep:460-478 ⇒ O(R) per new article; restore of B bookmarks ⇒ O(B·R).
4. **Unbounded tombstones / seen stamps** inflating R and S forever (A.2).
5. **UI-isolate JSON** for the archive (article_record_store.dart:348,:458), bookmarks (bookmark_provider.dart:288), backup parse (app_backup.dart:118, twice).
6. **2 s lock timeout under contention** (persistence_io:25,:114) — large S lengthens hold time; foreground mutations then return `failed` silently (`_commitPiece` ignores result, prep:717/731 → bytes on disk, manifest still pending → re-download next pass). PLAUSIBLE under load.

Suggested direction (not implemented): per-record files or SQLite (drift/sqlite3) with bodies out-of-line; add `mutateMany(refs, update)` single-lock batch used by reconcile/sweep/restore; skip lock when advisory read shows no-op; purge tombstones older than a horizon beyond any captured epoch; move encode/decode to a long-lived worker isolate.

---

## Part B — Backup / restore (lib/services/app_backup.dart)

### B.1 Format
- Single JSON doc, `format: "dondurma-backup"`, `version: 1` (:22-25, :47-68), pretty-printed (`withIndent(' ')`).
- Included: `createdAt`, `settings` (`SettingsProvider.backupValues()` settings_provider.dart:305-335, 27 keys), `subscriptions` (minus `notificationEpoch`, :54-57), `customCategories`, `categoryIcons`, `categoryOrder`, `bookmarks` (FeedItem JSON + `tags`), `readItems` [[feedUrl,id]…].
- Excluded: images/media, ArticleRecord bodies (incl. extracted full text), `appIcon`, onboarding/migration markers, `readRuleExemptions`, search state beyond `searchHistory`/`savedSearches`, feed validators/errors/backoff, observed-article history, legacy id-only bookmarks without snapshot (export iterates `bookmarkedItems` only — PLAUSIBLE loss for very old installs).

### B.2 Validation (`_parse` :114-163)
- `jsonDecode` FormatException → `notABackup`; non-map or wrong `format` → `notABackup`; `version` not int → `notABackup`; `version > 1` → `tooNew`.
- Types: list/map casts; any TypeError → `notABackup` (:159-162). Subscriptions require http(s) URL with host (:165-171). Bookmarks require non-empty `id` and `feedUrl` (:187-193). `readItems` malformed entries **silently dropped** (:152-155).
- Settings **values are not validated in `_parse`**; `restoreBackupValues` (settings_provider.dart:337-364) skips unknown keys / bad shapes per key with whitelist validators (:272-301).
- UTF-8 BOM: `utf8.decode` strips it — VERIFIED OK (scratch `bom.dart`).

### B.3 Apply order and atomicity (`restoreAppBackup` :75-97)
Order: **settings replaced first** (:83) → folders merged (:84-88) → feeds imported (:89) → bookmarks (:90) → tags (:91-93) → read marks (:94-95).
- Docs say the opposite: architecture.md:98 "… sonra kaynak, klasör, yer imi ve okundu işaretlerini ekler, **ayarları değiştirir**" (settings last). Code-doc mismatch. VERIFIED.
- No transaction/journal; every step persists independently ⇒ a throw after :83 leaves settings replaced + nothing else. Settings is the only *replacing* step; the rest are additive merges so re-running restore is mostly idempotent.

### B.4 Defects (with repro)

**D1 — Same GUID in two feeds: only first bookmark restored.** VERIFIED (repro R1).
- Root cause: bookmark_provider.dart:384 adds the id to `_bookmarkedItemIds` but `_indexSnapshots()` runs only after the loop (:389). For the 2nd item, `isBookmarked(id, feedUrl: B)` (:456-463) sees id present and `_snapshotFeedsById[id] == null` → returns true → skipped. Contradicts the per-instance identity rule (offline-storage.md:49 "aynı GUID'i taşıyan iki feed iki ayrı kayıttır").
- Input: `{"format":"dondurma-backup","version":1,"bookmarks":[{id:"g1",feedUrl:"https://a.test/feed",…},{id:"g1",feedUrl:"https://b.test/feed",…}]}` on empty app.
- Expected `summary.bookmarks == 2`; actual **1** (`list=[https://a.test/feed]`). Same issue loses the 2nd copy's tags (setTags requires `hasSavedCopy`).

**D2 — Non-atomic restore; settings applied before anything else.** VERIFIED via fault injection (repro R2).
- Input: backup with `settings.fontSize="xl"` + one subscription; `Hive.box('feeds').close()` before restore to make the folders step throw.
- Expected (atomic): fontSize stays `small`. Actual: `HiveError: Box not found`, fontSize = **`xl`**, subscriptions = 0. UI then shows `restoreFailed` (settings_screen.dart:1177) while settings were already replaced. Realistic triggers (disk full, process kill mid-restore, `setSyncBackground` → Workmanager platform error settings_provider.dart:358-363) are PLAUSIBLE.

**D3 — Restored read marks evaporate after the next mark at the cap.** VERIFIED (repro R5).
- `restoreReadRefs` (feed_provider.dart:1256-1262) fills up to `_readIdsHardCap` = 10000 (:789). Next normal mark → 10001 > cap → `_saveReadStates` (:813) → `ReadState.prune` (read_state.dart:88-92) keeps only refs of currently loaded items/bookmarks.
- Input: backup with 10000 `readItems` for unloaded articles; then mark any one article read and flush.
- Expected: ~10000 marks retained. Actual: `before=10000 after=0` (even the fresh mark dropped because it is not "live"). Also `refs.take(room)` counts duplicates/already-present refs against room → fewer marks than reported.

**D4 — Bookmark persistence not awaited; restore reports success before bookmarks are durable.** VERIFIED (code) — bookmark_provider.dart:391 `_saveBookmarkStates();` unawaited; two separate puts (:291-292). An error surfaces as an unhandled async error (observed in test output: `HiveError … _saveBookmarkStates … restoreBookmarks` when the box closed after restore), not as `restoreFailed`. Process kill right after the success toast ⇒ restored bookmarks lost (PLAUSIBLE timing).

**D5 — No size limit; UI-isolate parsing twice.** VERIFIED (code), impact PLAUSIBLE.
- `pickBackupFile` app_backup.dart:245-250 reads whole file (`readAsBytes` + `utf8.decode`) with no cap; `checkAppBackup` (:101 via settings_screen.dart:1139) and `restoreAppBackup` (:82) each `jsonDecode` the full text synchronously on the UI isolate; bookmarks with tags are `FeedItem.fromJson`'d twice (:142-151).
- Repro idea: 100–300 MB JSON (or a valid backup with 50k bookmarks with large `content`) → expect error/guard; actual: long UI freeze / OOM, then O(B·(R+S)) registration (A.3) churn in background.

**D6 — Unvalidated folder icon values stored verbatim.** VERIFIED (repro R4).
- `restoreFolders` subscription_provider.dart:603-606 → `_normalizedIcon` (:208-213): any non-int value is stored as `value.toString()`.
- Input: `customCategories:["Z"], categoryIcons:{"Z":{"evil":1}}` → stored icon string `"{evil: 1}"` (or a 1 MB string). Expected: rejected/defaulted.

**D7 — `version` lower bound unchecked.** VERIFIED (repro R3): `version: 0` and `-5` pass `checkAppBackup` (:126-130). Low severity; matters once v2 migrations exist.

**D8 — Unbounded unvalidated restored content triggers downloads.** PLAUSIBLE/low. Restored bookmarks' `content` image URLs become pending media (prep:333-339) and are fetched on unmetered networks; `link` is fetched for extraction. Same trust level as a feed, but a backup is a local file the user may receive from others.

Other notes:
- Duplicate subscriptions: deduped by `normalizeFeedUrl` against existing and within the backup (subscription_provider.dart:551-575). OK.
- Duplicate bookmarks (same feedUrl+id): deduped (`seen` set, bookmark_provider.dart:377-381). Id normalization differences (`normalizeItemId` trims/normalizes URLs) are not applied in this check — PLAUSIBLE duplicate if ids differ only in whitespace/URL form.
- Tags: applied only if the bookmark has no tags (app_backup.dart:91-93); each `setTags` re-encodes all tags (bookmark_provider.dart:142-148) ⇒ O(T²) for T tagged bookmarks.
- Unsupported version → `tooNew` toast (settings_screen.dart:1133). Corrupted JSON → `notABackup`. Picker/decode errors → `notABackup` (settings_screen.dart:1144).
- Registrations from restore carry no `expectedEpoch` (bookmark_provider.dart:403-408) — rely on `_restoreGeneration` + claimCheck. OK.

### B.5 Existing tests
- `test/app_backup_test.dart`: export→reset→restore round trip (:94), settings replaced incl. defaults (:185), desktop keeps syncBackground (:203), restored bookmarks get durable record & no download (:220), merge no duplicates (:272, same-feed only), bad-shape settings skipped (:293), markers not exported (:325), invalid files change nothing (:343-382: not JSON, empty, other JSON, OPML, newer version, broken subscription).
- `test/app_backup_file_test.dart`: pick UTF-8 (:52), cancel (:59), desktop save/.json suffix/failure (:80-101), share anchor (:103), Android save-to-device (:133-178).
- `test/settings_export_test.dart`: Android save-to-device offer (:123), desktop native dialog (:142).
- `test/tags_and_saved_searches_test.dart`: references restore paths (tags/saved searches).
- **Gaps**: no test for cross-feed same-GUID restore (D1), mid-restore failure/atomicity (D2), read-cap interaction (D3), awaited persistence (D4), size limits (D5), icon value validation (D6), version ≤ 0 (D7), restore performance with many bookmarks.

---

## Part C — Sync readiness

| Entity | Stable ID | Modified ts | Deletion tombstone | Notes |
|---|---|---|---|---|
| Subscription | normalized URL (subscription_provider.dart:556) | none | none (removed from list) | `notificationEpoch` device-local; settings per feed in same object |
| Folder | name string | none | none | icons/order separate maps |
| Bookmark | `(feedUrl, id)`; id = guid ?? link ?? `gen:feedUrl#title#date` (feed_service.dart:703-897, article_identity.dart:78-79) — deterministic across devices if same subscription URL | none (`savedAt` only in ArticleRecord, device-local) | none (removed) | full FeedItem snapshot |
| Tags | per bookmark | none | none | |
| Read marks | `(feedUrl,id)` set | none | none; unread = absence; **capped & pruned** (read_state.dart:88-92) so absence ≠ unread | |
| Settings | key | none | n/a | |
| ArticleRecord | ArticleRef + generation + tombstone + epoch | `savedAt` | yes, but **local fence semantics**, not sync | not synced; bodies are re-derivable |
| Device identity | **none** (grep for deviceId/uuid/installId: no hits) | | | |

Conclusion: not sync-ready. Needs per-entity `updatedAt` (HLC preferable), deletion tombstones with GC horizon, a device/install id, and read-state as an op-log or per-item LWW register (not a capped set). Backup format v1 lacks all of these, so it is snapshot-merge only (additive), which already shows on restore (cannot express unsubscribe/unbookmark/unread).

### Transport options (local-first, no account)

| Option | Pros | Cons |
|---|---|---|
| **WebDAV** (Nextcloud, etc.) | No vendor account; user-owned; simple file PUT/GET of a JSON/op-log; works on all platforms; reuses backup format | Need conflict handling (ETag If-Match); credentials storage; no push; slow on big files; user must have a server |
| **Self-hosted custom server** | Full control, op-log/CRDT endpoint, push possible | Contradicts "no account" unless optional; ops burden; security surface |
| **FreshRSS / Google Reader API** (also Miniflux, Inoreader) | Mature protocol: subscriptions, folders(tags), read/starred state with stream ids; server does fetching; ecosystem of servers | Server becomes source of truth (different architecture from local fetch); item IDs are server ids ⇒ mapping to `(feedUrl,id)`; no settings/keyword rules/tags model parity; needs account on that server |
| **Google Drive** (appDataFolder) | No server to run; free quota; works Android/desktop | Requires Google account + OAuth client/verification; iOS/Linux friction; privacy perception; API quotas |
| **iCloud** (CloudKit / key-value / ubiquity container) | Zero-config on Apple; private DB | Apple-only; KV store 1 MB limit; CloudKit needs native plugin; no Android |
| **P2P / LAN** (mDNS + direct, or Syncthing-style) | Truly no account/server; private | Both devices online simultaneously; NAT/discovery complexity; still needs CRDT/op-log + device ids; background limits on iOS/Android |

Pragmatic path: (1) add install id + `updatedAt`/tombstones to subscriptions/bookmarks/tags/read-state; (2) make backup v2 an op-log/LWW snapshot that can merge deletions; (3) ship WebDAV (or "sync folder" via SAF/Files) as first transport reusing that format; (4) treat Google Reader API as a separate "remote account" mode rather than sync.

---

## Repro artifacts
- `/tmp/claude-1000/s/212307928129/scratchpad/storage/repro/backup_repro_test.dart` — R1 (D1), R2 (D2), R3 (D7), R4 (D6), R5 (D3). Run: `cd <repo> && flutter test /tmp/claude-1000/s/212307928129/scratchpad/storage/repro/backup_repro_test.dart --plain-name R1`
- `/tmp/claude-1000/s/212307928129/scratchpad/storage/bom.dart` — BOM/version int checks.
- `/tmp/claude-1000/s/212307928129/scratchpad/storage/tomb.dart` — tombstone size (410 B).
