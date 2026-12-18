# Phase 4 görevi ve yürütme kontrol listesi

Bu dosya, Phase 4 görev metnini (kullanıcının verdiği hâliyle, birebir) ve yürütme durumunu tutar. Bağlam sıkıştırması veya yeni bir ajan oturumu gereksinimleri kaybetmesin diye vardır. Her adım bitince aşağıdaki liste güncellenir.

## Yürütme kontrol listesi

Durum: `[ ]` yapılmadı · `[~]` sürüyor · `[x]` bitti · `[!]` engellendi / doğrulanamadı (nedeni yanında)

1. [x] Sekiz commit'i incele ve `feat/technical-hardening`'e push et (`b04b789..9c5b555`)
2. [x] Dalın CI'ını tam commit'te doğrula
3. [x] Journal kurtarma + adillik `f5c81c1`; restore (B) `5f1d5d3`; regex (C) `f92ee6e`
4. [~] Kalan kritik yaşam döngüsü düzeltmeleri (D): Ctrl+F/Esc ve gizli panel odağı `844f248` + gerilemesi `1ee542d`, Windows pencere bulma `26d4cc9` (yalnız CI); 6 madde incelenmedi
5. [x] Native kilidi erişilebilir platformlarda doğrula (Linux yerel; Windows/macOS CI)
6. [x] Karşılaştırılabilir depolama benchmark'ları (E.2, J) — indeksli dal
7. [x] SQLite ve Drift prototipleri (E.3)
8. [x] Kanıta dayalı mimari seçimi, ADR-003
9. [x] `feat/indexed-storage` dalında göç destekli indeksli depolama (F, G); FTS5 değerlendirmesi (I)
10. [x] Hive anlık görüntü büyümesi (H) `15f5dbf`, gerileme düzeltmesi `5ab047e`
11. [x] Apple gizlilik bildirimi (L) `e032ec4`
12. [~] Gerçek uygulama kullanıcı deneyimi ölçümü (K): emülatör; fiziksel cihaz ve release AOT yok
13. [x] Son kalite kapıları (N): tam suite, 20× tekrarlar, mutasyon kontrolleri, kapsam
14. [x] İki dalı push et
15. [x] Türkçe son rapor ve teslim belgeleri (O): [PHASE4-FINAL-REPORT.md](PHASE4-FINAL-REPORT.md)

Yetki sınırları (özet; tam metin aşağıda): main'e merge yok, force push yok, tag yok, release yok, sürüm artırma yok, Play/App Store yok, imzalama kimlik bilgisi değişikliği yok.

## İlerleme notları

- `9c5b555` push edildi. Desktop CI 48649739744: Windows ve macOS journal/native kilit testleri SUCCESS, Linux SUCCESS. Branch verification 48649731208: iOS unsigned SUCCESS; Android ilk denemede Gradle ağ hatası (eklenti deposu), yeniden çalıştırıldı.
- A.3 + A.1: `f5c81c1`. Gerçek SIGKILL döngüsü 20/20 (`benchmarks/phase4/kill_loop_20_rounds.txt`).
- `9c5b555` CI tamamen yeşil: Android JDK 17 (yeniden çalıştırmada), iOS unsigned, Desktop Windows/macOS/Linux + analyze-test.
- B: kurtarma durumları, kurtarma ekranı, `RestoreCoordinator`. `factoryReset` koruması bu test düzeneğinde gözlemlenemiyor (sıfırlama düzenekte veriyi silmeden önce hata veriyor); yalnız kod incelemesiyle doğrulandı.
- C: regex; C.5 bedeli `benchmarks/phase4/regex_worker_vs_sync.json`.
- A.1 adillik testi: düzeltilmiş 10/10; bayatlık beklemesi kaldırılınca 2/10 geçiyor (güçlü yakalama); kuyruk devri turu kaldırılınca 8/10 geçiyor (zayıf yakalama).

## Görev metni (birebir)

```text
Dondurma RSS Reader — Phase 4: Indexed Storage Architecture, Final Data Integrity & Production Performance

0. Authorization and task continuity

Repository:

https://github.com/DevOpen-io/dondurma-rss-reader

Current branch:

"feat/technical-hardening"

You are authorized to push the eight reviewed local commits ending at "9c5b555" to the existing feature branch.

Before pushing:

- Inspect the complete commit range.
- Verify the working tree.
- Verify that no personal data, credentials, signing keys or unrelated changes are committed.
- Verify that no workflow can accidentally publish production artifacts.
- Preserve all existing commits.

You are authorized to create and push a separate branch:

"feat/indexed-storage"

You are NOT authorized to:

- Merge either branch into main.
- Force push.
- Create tags.
- Create releases.
- Increase the application version.
- Publish to Google Play or App Store.
- Modify production signing credentials.

This prompt is self-contained.

Do not stop because a previous Phase 3 prompt or conversation history is unavailable.

Read this entire document and the existing repository reports.

Persist the task requirements in:

"docs/technical-hardening/PHASE4-TASK.md"

Maintain an execution checklist so that context compaction or a new agent session does not lose the original requirements.

---

1. Mission

Act as a Principal Flutter Engineer, Database Architect, Performance Engineer, Reliability Engineer and QA Lead.

The objective is to make Dondurma RSS Reader exceptionally fast, reliable and memory-efficient on both mobile and desktop platforms.

The application must provide a comfortable experience for users with small subscriptions as well as very large article collections.

Prioritize:

1. Data integrity.
2. Crash-safe persistence.
3. Responsive UI.
4. Predictable memory usage.
5. Fast startup.
6. Fast article opening.
7. Fast search and filtering.
8. Efficient refresh.
9. Low maintenance overhead.
10. Cross-platform compatibility.

Do not optimize only synthetic microbenchmarks.

Optimize the complete user experience.

---

2. Current verified and reported state

Original main baseline:

"36636e6"

Previous independently reviewed journal candidate:

"b04b789"

Latest locally reported candidate:

"9c5b555"

Reported quality gates:

- 1,236 passing tests.
- Zero failures.
- Flutter Analyze clean.
- Eight new local commits.
- New native synchronization code not yet verified on Windows and macOS.

Reported improvements:

- Journal dirty-read defect reproduced and fixed.
- Previously acknowledged data loss reproduced.
- Shared reader locks introduced.
- Writer-priority gate introduced.
- Unknown write outcome distinguished from success.
- Write timeout under reader load: 72% → 0%.
- Write P95 under reader load: 1,600 ms → 6 ms.
- Large journal catch-up UI blocking: 381 ms → 5 ms.
- Warm read: 0.27 ms → 0.34–0.44 ms.
- Unchanged Hive snapshot rewrites prevented.
- Compaction disk-space safety improved.
- Abandoned temporary files cleaned.

Remaining reported limitations:

- Complete archive retained in memory.
- Compaction lock duration exceeds writer timeout.
- Actual Hive snapshot changes still grow the Hive file.
- Reader starvation has no verified upper bound.
- Android measurements performed only on an emulator.
- Windows/macOS native runtime verification missing.
- Apple privacy manifest missing or incomplete.
- Cache-clear failure message not directly tested.
- Earlier restore and regex correctness requirements remain unresolved.

Revalidate all relevant claims against source code, tests and raw measurements.

---

PHASE A — Preserve and independently verify the recent journal fixes

Audit the new commits before starting architectural migration.

Pay particular attention to:

- Shared reader locking.
- Exclusive writer locking.
- Writer-priority gate.
- Lock acquisition ordering.
- Kernel handle ownership.
- Process termination.
- Unknown commit outcomes.
- Failed append rollback.
- Journal tail folding.
- Compaction safety.
- Directory synchronization.
- Orphan temporary file cleanup.

A.1. Concurrency guarantees

Verify:

- Readers cannot observe an uncommitted mutation that is subsequently rolled back.
- Failed writes cannot corrupt another reader's cached offset.
- Acknowledged mutations cannot disappear.
- Reader and writer lock ordering cannot deadlock.
- Process death releases every relevant kernel lock.
- Multiple writers cannot corrupt the journal.
- Continuous reader activity cannot permanently starve writers.
- Continuous writer activity cannot permanently starve readers.

A writer-priority policy must not introduce unlimited reader starvation.

Evaluate bounded fairness where appropriate.

Test both reader-heavy and writer-heavy workloads.

A.2. Unknown write outcomes

Review the complete meaning of "StoreWriteResult.unknown".

An unknown outcome must never be treated as definite success or definite failure without additional evidence.

For every caller, define:

- How the outcome is resolved.
- Whether the operation is idempotent.
- Whether a retry is safe.
- Whether a durable read-back is required.
- Whether the user must be informed.
- Whether lifecycle fences remain valid.

Do not retry non-idempotent operations blindly.

A.3. Remaining journal recovery problems

The previous independent review identified additional recovery defects that were not part of the A–G addendum.

Investigate and fix:

- Corrupted journal header treated as an empty journal.
- Invalid or missing snapshot while a non-empty journal exists.
- Complete final frame with invalid checksum treated as a recoverable torn write.
- Unsupported journal format.
- Unexpected generation mismatch.
- Previously acknowledged frame corruption.
- Failed rollback leaving ambiguous durable state.
- Interrupted compaction.
- Interrupted migration.

A checksum failure is not proof that a frame was never committed.

Do not silently truncate or overwrite potentially acknowledged data.

Preserve recovery evidence and fail closed when consistency cannot be established.

Use deterministic fault injection, real filesystem tests and actual process termination.

---

PHASE B — Complete previously missing restore correctness work

The original Phase 3 task was unavailable in the previous agent session.

The following requirements are therefore explicitly restated.

Inspect:

- "lib/services/restore_journal.dart"
- "lib/services/app_backup.dart"
- "lib/main.dart"
- "lib/services/background_fetch_service.dart"
- All participating providers.

B.1. Restore recovery failure

Previous source inspection found that "RestoreJournal.recover()" can return false after failure while "main.dart" continues startup.

Revalidate and reproduce.

Replace ambiguous boolean outcomes with explicit recovery states:

- No recovery required.
- Recovery completed.
- Recovery pending.
- Recovery failed.
- Corrupted journal.
- Unsupported journal format.
- Storage unavailable.

Do not allow normal writable startup when unresolved recovery may leave inconsistent data.

Provide a minimal localized recovery interface.

Allow safe retry.

Do not expose raw exceptions or personal file paths to users.

B.2. Corrupted restore journals

Previous source inspection found that unreadable restore journals were deleted.

Revalidate and fix.

Requirements:

- Preserve corrupted recovery information.
- Quarantine safely where appropriate.
- Prevent incompatible writes.
- Never report corrupted recovery as successful.
- Never automatically factory reset to resolve an unknown journal.

B.3. Restore transaction isolation

A rollback mechanism is not sufficient if unrelated writes can occur during restore.

Prevent incompatible operations from racing restore:

- Foreground refresh.
- Background refresh.
- Bookmark creation/removal.
- Settings changes.
- Subscription changes.
- Read-state writes.
- Cache cleanup.
- Factory reset.
- Article preparation.
- Notification side effects.
- Another restore request.

Implement a safe transaction coordination protocol.

Do not introduce nested-lock deadlocks.

Defer irreversible side effects until successful commit.

Test failures at every persistence boundary.

Include:

- Disk full.
- Permission denied.
- Process termination.
- Failed rollback.
- Restart during rollback.
- Repeated recovery.
- Concurrent restore/reset.
- Concurrent bookmark changes.
- Existing backup compatibility.

A failed restore must never erase an unrelated legitimate user mutation.

---

PHASE C — Complete previously missing regex correctness work

Preserve the existing optimized literal keyword scanner and its Unicode equivalence tests.

Inspect:

- "bounded_regex_matcher.dart"
- "feed_list_filter.dart"
- "temp_cache_membership.dart"
- "feed_provider.dart"
- "background_fetch_service.dart"
- "keyword_input_sheet.dart"

C.1. Cache identity

Previous inspection found that verdict cache identity uses text lengths and "String.hashCode".

Distinct texts with identical hash and length may incorrectly share a result.

Implement collision-safe cache equality.

Test deterministic collisions.

Preserve title-only behavior, Unicode matching and source-specific article identity.

C.2. Complete settlement

Previous inspection found that "KeywordExcluder.settle()" can enqueue an incomplete set of rules because "excludes()" uses short-circuit evaluation.

Implement complete request-scoped evaluation.

Test:

- Only-show rules.
- Global exclusions.
- Feed-specific exclusions.
- Multiple budgeted rules.
- Mixed regex and literal rules.
- Cache eviction during settlement.
- Rule changes.
- Cancellation.
- Timed-out rules.

Do not perform automatic mark-as-read or offline membership decisions using provisional verdicts.

C.3. Bounded resource usage

Bound:

- Pending worker queue.
- In-flight batch size.
- Compiled-pattern cache.
- Main-isolate rule cache.
- Pending settlement requests.
- Worker message payloads.
- Obsolete request retention.

Implement cancellation and backpressure.

Prevent repeated cache eviction from producing an endless reevaluation cycle.

C.4. Worker reliability

Handle:

- Worker spawn failure.
- Startup timeout.
- Unexpected exit.
- Uncaught exception.
- Disposal during startup.
- Stale worker messages.
- Cancellation.
- Worker restart.

Every request must eventually complete, cancel or fail explicitly.

No unresolved idle futures.

C.5. Regex safety

Review the "_needsBudget()" heuristic.

A custom complexity heuristic is not proof that every accepted synchronous regex is safe.

Evaluate running all user-defined regex patterns under bounded execution while keeping literal keyword matching on its optimized fast path.

Preserve legitimate existing rules.

Do not silently delete, disable or reinterpret user rules.

Use visible localized status explanations.

Measure multilingual English, Turkish and Spanish workloads.

---

PHASE D — Remaining lifecycle and platform reliability

Review all remaining high-priority risks in:

"docs/technical-hardening/REMAINING-RISKS.md"

Investigate:

- Recovered lifecycle gate with pending reset.
- Foreground/background Hive ownership handoff.
- TH-026 handoff race.
- Subscription mutation after reset begins.
- Application shutdown persistence.
- Bookmark removal during active media download.
- Concurrent Hive writers.
- Factory reset recovery.
- Windows localized-window activation.
- Invisible desktop startup errors.
- Keyboard focus after Ctrl+F and Escape.
- Hidden panels receiving focus.

Reproduce before changing behavior.

Keep fixes scoped and independently testable.

Do not assume that ArticleRecordStore locking protects unrelated Hive writes.

---

PHASE E — Indexed storage decision and production candidate

E.1. Why the architecture decision is being reopened

Reported 50,000-record measurements:

Metric| Journal| SQLite prototype
Reported memory consumption| ~3.5 GB| 27 MB
Cold list operation| 8,300 ms| 147 ms
Journal compaction lock| ~16 seconds| Not measured

Journal warm mutation performance is excellent.

However, the full decoded archive remains resident in memory and scales poorly.

A fast individual mutation does not compensate for excessive memory consumption, slow cold access or long exclusive compaction periods.

The owner has authorized development of an indexed SQLite storage candidate on a separate feature branch.

This is not authorization to activate it in production.

E.2. Validate benchmark equivalence first

Reproduce the journal and SQLite comparisons.

Verify that both measurements use equivalent:

- Dataset.
- Article identities.
- Article body sizes.
- Metadata.
- Ownership semantics.
- Durability guarantees.
- Transaction boundaries.
- Query output.
- Pagination.
- Cache state.
- Measurement environment.

Distinguish:

- Absolute process RSS.
- Incremental memory increase.
- Peak RSS.
- Steady-state RSS.
- Android PSS.
- Database page cache.
- Dart object allocations.

Do not compare absolute journal RSS with incremental SQLite RSS and present them as identical metrics.

Do not compare full journal archive materialization with a SQLite query returning only one metadata page without documenting the difference.

Measure both equivalent operations and optimized real application operations separately.

E.3. Storage alternatives

Compare:

Candidate A — Current hardened journal

Preserve as the immediate reference.

Candidate B — Journal plus lazy immutable article bodies

Implement a bounded prototype.

Evaluate whether separating bodies solves memory and compaction problems without introducing unnecessary complexity.

Candidate C — Direct SQLite

Implement a comparable durable storage prototype.

Candidate D — SQLite with Drift

Implement a comparable minimal prototype.

Do not skip Drift solely because code generation is required.

Evaluate the development and maintenance costs explicitly.

Candidate E — SQLite metadata plus external article bodies

Evaluate only if measurements show meaningful advantages over storing article bodies inside SQLite.

Keep the existing media pool unless a change is justified.

E.4. Architecture direction

SQLite is the preferred candidate for investigation because the reported scalability results are compelling.

However, final adoption depends on:

- Correctness parity.
- Crash recovery.
- Memory efficiency.
- User-facing performance.
- Platform compatibility.
- Migration safety.
- Maintenance complexity.
- Binary size.
- Dependency suitability.

If direct SQLite offers equivalent reliability and lower complexity than Drift, it may be selected.

If Drift provides significant maintainability, migration or query safety benefits without material performance regression, it may be selected.

Do not select a framework based on popularity.

Create a new ADR documenting the decision.

---

PHASE F — Implement the indexed storage candidate

Create:

"feat/indexed-storage"

Base it on the completed correctness candidate.

Do not mix experimental database dependencies into the hardening branch.

F.1. Scope

Initially migrate the durable article archive responsibilities.

Do not unnecessarily migrate every Hive setting or unrelated application preference.

Keep existing provider APIs stable where practical.

Create clear repository boundaries without excessive abstraction.

F.2. Data model

Preserve all existing semantics:

- Composite ArticleRef identity.
- Feed-specific GUIDs.
- Metadata.
- Article bodies.
- Bookmark ownership.
- Temporary cache ownership.
- First-seen timestamps.
- Tombstones.
- Record generations.
- Lifecycle epochs.
- Retry state.
- Preparation state.
- Media manifests.
- Legacy quarantine.
- Existing backup behavior.

Suggested database entities:

- Articles.
- Article content.
- Article ownership.
- Article media references.
- First-seen observations.
- Storage lifecycle metadata.
- Quarantined records.

These are suggestions.

Choose the schema based on actual access patterns.

Do not normalize every small field into its own table unnecessarily.

F.3. Indexed and lazy operations

Support:

- Indexed single-record lookup.
- Metadata-only reads.
- Lazy body loading.
- Keyset pagination where appropriate.
- Efficient source queries.
- Efficient ownership queries.
- Pending preparation queries.
- Retry scheduling queries.
- Batch operations.
- Atomic multi-record mutation.
- Efficient cleanup queries.

Do not load all article bodies to show a list.

Do not retain the entire durable archive in memory.

Do not transfer complete article bodies between isolates when only metadata is needed.

F.4. Worker architecture

Use a dedicated database worker or an equivalent architecture that keeps synchronous database operations away from the Flutter UI isolate.

Provide:

- Bounded operation queues.
- Backpressure.
- Cancellation where semantically safe.
- Interactive request prioritization.
- Maintenance scheduling.
- Fairness.
- Safe shutdown.
- Explicit error handling.

Do not use unlimited worker isolates.

Do not spawn a new database isolate for every query.

F.5. Database durability

Evaluate appropriate SQLite settings.

Requirements:

- WAL where supported and suitable.
- Verified durability configuration.
- Prepared statements.
- Transactions.
- Foreign key integrity where applicable.
- Unique identity constraints.
- Busy handling.
- Explicit migration versions.
- Checkpoint policy.
- Integrity checks.
- Corruption handling.

Do not use unsafe synchronous modes to artificially improve performance.

Verify that SQLite transactions preserve the existing lifecycle and generation fences.

SQLite ACID transactions do not automatically cover Hive boxes or external media files.

Explicitly handle cross-resource consistency.

---

PHASE G — Safe migration from all existing archive formats

The new indexed storage candidate must support migration from:

- Legacy v1 archive.
- v2 snapshot archive.
- v3 snapshot plus journal archive.
- Relevant Web storage formats where applicable.

G.1. Migration protocol

Implement a recoverable migration state machine.

Required steps:

1. Identify the existing storage format.
2. Validate source consistency.
3. Resolve or reject pending recovery states.
4. Estimate disk-space requirements.
5. Establish exclusive migration ownership.
6. Prevent incompatible background work.
7. Persist migration state.
8. Create the new database separately.
9. Stream or batch source records.
10. Verify article identities.
11. Verify metadata.
12. Verify content integrity.
13. Verify ownership.
14. Verify generations and epochs.
15. Verify tombstones.
16. Verify first-seen observations.
17. Verify quarantine records.
18. Verify media references.
19. Verify database integrity.
20. Atomically activate the verified backend.

Do not delete the original data before successful verification.

Use bounded-memory migration.

If the current JSON format prevents bounded decoding, investigate a streaming parser or another safe strategy.

Measure migration peak memory.

G.2. Failure and rollback

Distinguish:

- Migration failed before activation.
- Migration interrupted.
- Migration succeeded but activation failed.
- Failure immediately after activation.
- Failure after new database writes.
- Downgrade to an older app.

An old archive copy becomes stale after new database writes.

Do not claim lossless downgrade simply because the old copy exists.

Define a verified rollback or export policy.

Avoid indefinite hidden copies of user-deleted content.

Factory reset must remove every relevant archive, database, journal, WAL and migration artifact.

G.3. Testing

Test:

- Empty archive.
- Small archive.
- Large archive.
- Legacy format.
- Journal replay.
- Duplicate GUIDs.
- Invalid records.
- Missing media.
- Missing bodies.
- Corrupted source.
- Insufficient disk space.
- Disk full during migration.
- Process termination at every meaningful migration boundary.
- Restart during migration.
- Repeated migration.
- Concurrent background activity.
- Failed activation.
- Recovery after failed activation.
- Backup/restore after migration.
- Reset during migration.

Use actual process termination and real filesystem tests where possible.

---

PHASE H — Solve remaining Hive snapshot growth

The previous work prevented rewriting unchanged snapshots.

Preserve that improvement.

However, actual list changes can still append several megabytes to "feeds.hive".

Investigate:

- Snapshot write frequency.
- Number of overwritten Hive entries.
- Actual obsolete-byte ratio.
- Hive compaction policy.
- Startup impact.
- Disk write amplification.
- Foreground/background coordination.
- Crash recovery.

Evaluate:

1. More appropriate Hive compaction policy.
2. Smaller per-feed snapshots.
3. Incremental snapshot persistence.
4. Indexed feed metadata persistence.
5. Eventually moving the active feed cache into the selected database, only if justified.

Do not force Hive compaction on every startup or every refresh.

Do not move all preferences into SQLite simply for architectural uniformity.

Measure repeated genuine feed changes, not only identical snapshots.

Test at least 100 consecutive simulated refresh cycles.

Report file size, startup latency, total bytes written, peak disk usage and UI stalls.

---

PHASE I — Search and future scalability

Preserve current search semantics.

Evaluate SQLite FTS5 as a future capability.

Measure:

- Title search.
- Description search.
- Article body search.
- Source filtering.
- Bookmark filtering.
- Date filtering.
- Combined queries.
- Index size.
- Index update cost.
- Index rebuild duration.

Use Turkish, Spanish and English text.

Preserve current substring matching behavior where required.

Do not silently replace substring search with token-based search.

Do not add new user-facing full-text search features in this phase unless explicitly authorized.

Prepare the architecture so future search improvements do not require another complete storage migration.

---

PHASE J — Performance benchmark requirements

Measure all relevant storage candidates at:

- 100 records.
- 1,000 records.
- 5,000 records.
- 10,000 records.
- 25,000 records.
- 50,000 records.
- 100,000 records.

Test 250,000 records only where practical and resource-safe.

Use realistic body sizes and multilingual datasets.

Include duplicate bodies, tombstones, media references, ownership and quarantine.

Keep active RSS cache workloads separate from durable archive workloads.

J.1. Required metrics

Measure:

- Cold initialization.
- Time to first metadata page.
- Warm metadata lookup.
- Cold metadata lookup.
- Single-body retrieval.
- Metadata mutation.
- Body mutation.
- Batch mutation.
- Search latency.
- Pagination latency.
- Peak memory.
- Steady-state memory.
- Idle memory.
- CPU time.
- Disk write bytes.
- Disk read bytes.
- Write amplification.
- Storage size.
- Temporary disk-space peak.
- Checkpoint or compaction duration.
- Lock duration.
- Reader/writer wait times.
- Migration duration.
- Migration peak memory.
- Recovery duration.
- Binary size impact.

Use both small and large datasets.

J.2. Methodology

Use identical hardware, datasets and durability semantics.

Run interleaved A/B/A/B or randomized paired tests.

Measure the raw fsync cost alongside durability-sensitive benchmarks.

Do not ignore changes in disk load or thermal conditions.

Report:

- Median.
- P95.
- P99 where sample size supports it.
- Maximum.
- IQR.
- Sample count.
- Effect size.
- Confidence intervals where appropriate.

Keep raw data in JSON or CSV.

Do not fabricate missing metrics.

J.3. Suggested performance targets

Targets must be evaluated on a documented reference device.

At 10,000 durable articles:

Metric| Target
Warm metadata lookup P95| Under 5 ms
Single-body retrieval P95| Under 20 ms
Durable metadata update P95| Under 15 ms
First metadata page P95| Under 50 ms
User-visible search response| Under 100 ms
Storage-related UI blocking P95| Under 4 ms

At 50,000 and 100,000 articles:

- No full archive materialization in the UI process.
- Predictable memory growth.
- No out-of-memory failures.
- No multi-second interactive storage stalls.
- Efficient indexed queries.
- Bounded maintenance work.
- Safe concurrent operations.

Do not weaken correctness or durability to reach these targets.

---

PHASE K — Real application user experience

The previous smoke tests identified startup-related stalls and limited scrolling measurements.

Improve the evidence.

Use the actual application entry point and production-like profile or release builds.

Test:

- Fresh installation.
- Upgrade from v2.
- Upgrade from v3.
- Cold startup.
- Warm startup.
- First usable feed list.
- Large archive.
- Continuous scrolling.
- Rapid feed switching.
- Search during refresh.
- Bookmark during background work.
- Article opening.
- Offline article opening.
- Marking hundreds of articles read.
- Cache cleanup.
- Backup.
- Restore.
- Factory reset.
- Process termination.
- Recovery.

Collect actual Flutter frame timing data:

- Frame P50.
- Frame P95.
- Frame P99.
- Janky frame percentage.
- Longest frame.
- UI thread timing.
- Raster thread timing.
- Startup latency.
- Peak and steady memory.

Do not limit scrolling verification to the first few thousand pixels.

Test sustained scrolling and mixed workloads.

Include 60 Hz and higher-refresh-rate environments where available.

Do not claim a 120 FPS experience without measurement.

K.1. Android startup profiling

The previous controls suggested that earlier 144–181 ms stalls were contaminated by startup activity rather than storage alone.

Do not treat the root cause as definitively established without profiling.

Investigate:

- Flutter engine initialization.
- Plugin initialization.
- Hive opening.
- Native asset loading.
- First widget tree build.
- Shader/raster activity.
- Notification initialization.
- Storage recovery.
- Migration.
- Garbage collection.

Separate OS startup from first usable application UI.

Do not defer mandatory recovery merely to improve startup numbers.

Physical Android measurements require an available authorized device.

If unavailable, report emulator-only evidence.

---

PHASE L — Apple Privacy Manifest

Review official Apple documentation.

References:

https://developer.apple.com/documentation/bundleresources/privacy-manifest-files

https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest

Audit:

- Native application code.
- FFI code.
- Disk-space APIs.
- File timestamp APIs.
- User defaults.
- Relevant third-party SDK requirements.

Determine the actual required reason API usage.

Create or update "PrivacyInfo.xcprivacy" where required.

Use approved reasons that accurately describe application behavior.

Do not invent reason codes.

Do not falsely declare privacy practices.

Verify target membership and the final built application bundle.

Evaluate restoring safe disk-space detection where platform rules permit.

Verify iOS and macOS requirements separately.

Unsigned compilation alone does not prove App Store acceptance.

---

PHASE M — CI and platform verification

Push the reviewed hardening commits.

Run CI on the exact candidate commit.

Required checks:

- Flutter Analyze.
- Full Flutter test suite.
- Coverage.
- Formatting.
- Android APK/AAB.
- JDK 17 lint.
- Linux release.
- Linux native storage tests.
- Windows release.
- Windows native storage tests.
- macOS release.
- macOS native storage tests.
- iOS unsigned compilation.
- Web build and backend verification where supported.

Test both:

- Hardened journal branch.
- Indexed storage candidate branch.

Keep publishing workflows isolated.

Verify the new native shared/exclusive synchronization code on every supported native platform.

A successful compilation is not sufficient evidence that native synchronization works.

Report unavailable runners as NOT VERIFIED or BLOCKED.

Do not report cancelled jobs as PASS.

Preserve the non-publishing verification workflow.

Remove temporary branch-specific push triggers only when final verification evidence has been collected.

---

PHASE N — Regression and fault-injection requirements

Add or complete tests for:

- Failed cache-clear user-visible error.
- Journal dirty read.
- Unknown commit outcome.
- Reader starvation.
- Writer starvation.
- Corrupted journal recovery.
- Failed journal rollback.
- Restore isolation.
- Corrupted restore journal.
- Regex hash collision.
- Regex settlement.
- Worker failure.
- Worker resource limits.
- Lifecycle handoff.
- Native lock behavior.
- Database schema migration.
- Legacy archive migration.
- Disk exhaustion.
- Process termination.
- Factory reset.
- Backup compatibility.

Run shared storage contract tests against every production candidate.

Repeat critical concurrency and recovery suites at least 20 times where practical.

Use mutation testing or intentional temporary defect injection to verify that important regression tests fail when the protection is removed.

Restore all intentional mutations before committing.

Do not weaken assertions.

Do not increase timeouts merely to hide actual failures.

Document every modified test threshold.

Clean temporary test files, processes and worker bundles safely.

---

POSITIVE PROMPT

- Preserve all proven performance gains.
- Protect user data above all.
- Fix independently identified defects.
- Use real regression tests.
- Use real process termination.
- Use explicit recovery states.
- Use crash-safe transactions.
- Use bounded synchronization.
- Ensure fair reader/writer behavior.
- Keep literal keyword filtering fast.
- Preserve valid regex semantics.
- Use collision-safe identity.
- Use bounded worker queues.
- Use lazy article body loading.
- Use metadata-only queries.
- Use efficient indexed storage.
- Use a dedicated storage worker where appropriate.
- Minimize UI isolate blocking.
- Minimize memory allocation.
- Minimize write amplification.
- Keep startup responsive.
- Benchmark real workloads.
- Measure low-resource behavior.
- Preserve platform support.
- Preserve offline functionality.
- Preserve privacy-first and local-first behavior.
- Document migration and rollback guarantees.
- Report numerical evidence.
- Separate independent changes into logical commits.
- Report remaining limitations honestly.

NEGATIVE PROMPT

- Do not rewrite the entire application.
- Do not redesign the UI.
- Do not replace Provider unnecessarily.
- Do not introduce mandatory cloud services.
- Do not add analytics or advertising.
- Do not remove existing functionality.
- Do not silently delete corrupted recovery journals.
- Do not treat unknown commit outcomes as success.
- Do not silently discard acknowledged mutations.
- Do not expose uncommitted mutations.
- Do not allow uncontrolled reader or writer starvation.
- Do not bypass native locks.
- Do not weaken lifecycle fences.
- Do not silently disable valid user rules.
- Do not use hash equality alone for regex verdict identity.
- Do not permit unbounded worker queues.
- Do not act on provisional filter results.
- Do not load the full archive for a single metadata operation.
- Do not retain every article body in memory.
- Do not rewrite all storage merely to update a single record.
- Do not select SQLite without verifying semantic parity.
- Do not skip Drift without evaluating it.
- Do not use unsafe SQLite durability settings.
- Do not introduce uncontrolled dual writes.
- Do not delete migration sources before verified activation.
- Do not claim safe downgrade without evidence.
- Do not move all Hive preferences unnecessarily.
- Do not perform aggressive maintenance on every startup.
- Do not fake privacy declarations.
- Do not disable Android lint.
- Do not weaken signing requirements.
- Do not remove failing tests.
- Do not fabricate measurements.
- Do not claim emulator testing is physical-device testing.
- Do not claim that compilation proves runtime correctness.
- Do not modify personal application installations.
- Do not merge into main.
- Do not publish production releases.

---

PHASE O — Deliverables and final reporting

Create:

- "PHASE4-TASK.md"
- "PHASE4-FINAL-REPORT.md"
- "FINAL-CORRECTNESS-MATRIX.md"
- "JOURNAL-INTEGRITY-REPORT.md"
- "RESTORE-INTEGRITY-REPORT.md"
- "REGEX-CORRECTNESS-REPORT.md"
- "ADR-003-indexed-storage.md"
- "INDEXED-STORAGE-COMPARISON.md"
- "STORAGE-MIGRATION-VERIFICATION.md"
- "HIVE-GROWTH-ANALYSIS.md"
- "USER-EXPERIENCE-PERFORMANCE.md"
- "APPLE-PRIVACY-AUDIT.md"
- "PLATFORM-MATRIX.md"

Update existing reports instead of creating unnecessary duplicates.

Store raw performance data and reproducible test commands.

Required final comparison table

Metric| Original JSON| Hardened journal| SQLite| Drift| Selected candidate

Include equivalent measurements for:

- 1K articles.
- 10K articles.
- 50K articles.
- 100K articles.

Separate JIT, release AOT, emulator and physical-device results.

Required final Turkish report

Include:

1. Starting commit and branch.
2. Final hardening commit.
3. Final indexed-storage commit.
4. GitHub links.
5. Problems reproduced.
6. Problems fixed.
7. Problems not reproduced.
8. Remaining risks.
9. Restore verification.
10. Regex verification.
11. Journal recovery verification.
12. Reader/writer fairness.
13. Architecture comparison.
14. Selected backend and justification.
15. Database schema.
16. Migration protocol.
17. Migration fault-injection results.
18. Rollback policy.
19. Startup performance.
20. Article-opening performance.
21. Search performance.
22. UI frame performance.
23. RAM consumption.
24. CPU consumption.
25. Disk write amplification.
26. Storage size.
27. Binary size.
28. Hive growth results.
29. Privacy manifest verification.
30. Platform verification.
31. CI results.
32. Test count.
33. Coverage.
34. Flaky test results.
35. Manual verification requirements.
36. Dependency changes.
37. Commit list.

Provide independent verdicts:

- Hardened journal correctness.
- Restore correctness.
- Regex correctness.
- Indexed storage readiness.
- Migration readiness.
- User experience readiness.
- Merge readiness.
- Production release readiness.

Use:

- READY
- READY WITH LIMITATIONS
- PARTIALLY COMPLETE
- BLOCKED
- NOT READY

Do not use one overall verdict to conceal unresolved critical issues.

---

FINAL EXECUTION ORDER

1. Review and push the eight existing commits.
2. Verify the exact branch CI.
3. Complete missing journal recovery, restore and regex correctness tasks.
4. Complete remaining critical lifecycle fixes.
5. Verify native locking on available platforms.
6. Establish comparable storage benchmarks.
7. Build the indexed SQLite and Drift prototypes.
8. Select the strongest architecture based on evidence.
9. Implement the migration-capable indexed storage candidate on its separate branch.
10. Address actual Hive snapshot growth.
11. Complete privacy manifest verification.
12. Measure actual application user experience.
13. Execute all final quality gates.
14. Push both reviewed feature branches.
15. Return the complete Turkish report.

Do not stop after producing a plan.

Do not require previous conversation history.

Do not start another microbenchmark-only optimization sprint.

If a verification environment is unavailable, continue all independent work and document the limitation.

The final objective is not merely a fast journal or a fast database.

The objective is a Dondurma RSS Reader that remains fast, lightweight, responsive and reliable throughout years of real-world use.

Never trade user data integrity for performance.
```
