# Phase 5 görevi ve yürütme kontrol listesi

Bu dosya Phase 5 görev metnini (kullanıcının verdiği hâliyle, birebir) ve yürütme durumunu tutar. Bağlam sıkıştırması veya yeni bir ajan oturumu gereksinimleri kaybetmesin diye vardır. Her adım bitince aşağıdaki liste güncellenir.

## Yürütme kontrol listesi

Durum: `[ ]` yapılmadı · `[~]` sürüyor · `[x]` bitti · `[!]` engellendi / doğrulanamadı (nedeni yanında)

Başlangıç: `feat/technical-hardening` `787d162`, `feat/indexed-storage` `482d7f6` (2026-12-12 yeniden doğrulandı: yerel = uzak, main'in 75 / 92 commit önünde, indexed hardening'i içeriyor).

1. [x] İki dalı yeniden doğrula
2. [x] Arka uç kimliği ve desteklenmeyen şema koruması (A, B): `0e0b539`, `52988f0`
3. [x] Göç ve fabrika ayarı doğrulaması (B, C): `fdd6127`, `82f625f`, `084ab40`; TH-027 `7a641bf`
4. [x] Kalan altı yaşam döngüsü incelemesi (D): `fa42988`, `6b4d70c`, `8191929`, `bfbae47`, `8257b18`, `b373190`
5. [x] Çözülmemiş kararsız testler (E): `613c00d`, `3942f4d`; adillik testi kök sebebi belgelendi (deneysel güncellik)
6. [x] Hedefli indeksli sorgular (F): `102c057`
7. [x] Veritabanı worker güvenilirliği (G): `c4b13da`, `b4a5f04`
8. [x] Kullanıcıya görünen takılmaların profili (H): `f1e3e60` (emülatör)
9. [x] SQLite açık CI (J): `1e0ed70`, `eadad6c`; `48900012900` 7/7
10. [x] Yalıtılmış release eşdeğeri test derlemeleri (I, K): `db67787`; APK'lar yerelde, SHA-256 raporda
11. [x] Son kalite kapıları (L): tam suite iki dal, bayrak açık suite, kapsam, öldürme döngüleri 3 × 20/20, 20× tekrarlar
12. [x] İki dalı push et
13. [x] Son kabul raporu: `feat/indexed-storage` dalında `PHASE5-FINAL-REPORT.md`

Yetki sınırları (özet; tam metin aşağıda): iki özellik dalına commit ve push serbest. main'e merge yok, force push yok, tag yok, release yok, sürüm artırma yok, store gönderimi yok. Üretimde SQLite'ı açmak, main merge ve yayın sahibin açık onayına bağlı.

## İlerleme notları

- Fiziksel cihaz yok: Android kabulü sahibe bırakıldı (`REAL-DEVICE-TEST-CHECKLIST.md`).
- Emülatör bir kez GPU hatasıyla çöktü; `swiftshader_indirect` ile sürdürüldü.
- Kendi gerilemem (`8257b18`) tam suite'i 20 dakika asılı tuttu; `b373190` ile düzeltildi.

## Görev metni (birebir)

```text
Dondurma RSS Reader — Phase 5: Final Production Acceptance & Indexed Storage Activation Readiness

Mission

This is the final engineering acceptance phase before owner-approved merge and release preparation.

Do not initiate another broad architecture research sprint.

The storage architecture decision is now:

- Direct SQLite for the durable article archive.
- Hive for existing settings and appropriate small application state.
- Filesystem storage for offline media.
- Existing optimized feed snapshot persistence.
- Dedicated database worker.
- Lazy article body loading.
- WAL with synchronous=FULL.

Preserve the existing hardened journal as the migration source and compatibility implementation.

The selected SQLite architecture is approved as the target architecture, but production activation and main merge still require explicit owner approval.

Repository and branches

https://github.com/DevOpen-io/dondurma-rss-reader

Verified starting candidates:

- "feat/technical-hardening" — "787d162"
- "feat/indexed-storage" — "482d7f6"

Verified GitHub state:

- Hardening: 75 commits ahead of main.
- Indexed: 92 commits ahead of main.
- Indexed contains the complete hardening branch.
- Hardening CI: 1,275 passing tests.
- Indexed CI: 1,311 passing tests.
- Both analyzers clean.
- Android, Linux, Windows, macOS and unsigned iOS builds passed.
- Windows and macOS journal tests passed.

Revalidate the current repository state.

This prompt is self-contained. Save it to:

"docs/technical-hardening/PHASE5-TASK.md"

Maintain a persistent execution checklist.

You may commit and push both feature branches.

You may not merge into main, force push, create tags, publish releases, increase the application version or submit to stores.

---

A. P0 — Persistent storage backend identity

Current storage selection relies on:

"DONDURMA_INDEXED_STORAGE"

The previous migration removes the old journal source after SQLite activation.

This introduces a risk when a subsequent build is compiled with the feature flag disabled.

Implement a durable backend identity and activation policy.

Requirements:

- Once a verified indexed archive is activated, compatible future builds must not silently fall back to a new empty journal.
- A disabled build flag must not cause existing indexed data to be ignored or overwritten.
- A database with an unsupported schema must fail closed.
- An unreadable or corrupted database must not be treated as an absent database.
- Existing active storage must never be replaced by a new empty database.
- Backend activation must remain crash-safe.
- The build flag may control permission to initiate migration, but must not silently change the authoritative backend after activation.
- Document the compatibility policy for genuinely older application binaries that cannot understand SQLite.

Test:

- Journal-only installation.
- SQLite-enabled upgrade.
- Subsequent compatible build with migration flag disabled.
- Existing SQLite database and stale journal.
- Unsupported newer schema.
- Corrupted SQLite database.
- Missing activation metadata.
- Interrupted activation.
- Concurrent backend discovery.
- Background worker using the authoritative backend.
- Factory reset under every supported backend state.

Do not create uncontrolled dual writers.

B. P0 — Database migration and downgrade protection

Inspect:

- "indexed_archive.dart"
- "indexed_archive_api.dart"
- "article_record_store.dart"
- "archive_stream.dart"

The independent review found that "_isActive()" returns false when the existing SQLite database has a different schema version.

Investigate whether this can reach a destructive replacement path in "_migrate()" or "_activate()".

Reproduce the issue.

Implement explicit distinction between:

- No database exists.
- Verified active database.
- Migration in progress.
- Inactive candidate database.
- Unsupported database version.
- Corrupted database.
- Database temporarily unavailable.
- Unknown activation state.

Never overwrite an existing unsupported database.

Add direct end-to-end v1-to-SQLite migration tests.

Add missing tests for:

- Actual write failure during database copy.
- Disk exhaustion after migration has started.
- Checkpoint failure.
- Activation rename failure.
- Directory synchronization failure.
- Source removal failure.
- Backup and restore after migration.
- Repeated activation.
- Concurrent migration.
- Process termination at meaningful persistence boundaries.

Review the current migration memory claim.

The streaming parser is bounded by individual records and input chunks, but touched-record verification and journal replay may retain additional state.

Measure a large journal with many modified records rather than only a compacted snapshot.

Report actual peak RAM and temporary disk consumption.

Migration must expose a meaningful state to the application.

The user must not mistake a migrating or unavailable archive for an empty archive.

Prevent repeated uncontrolled migration attempts after permanent failures.

C. P0 — Complete factory reset coverage

Verify that factory reset removes or securely retires all relevant application-owned storage:

- Current SQLite database data.
- SQLite WAL.
- SHM files.
- Temporary migration database.
- Legacy v1 archive.
- Legacy v2 archive.
- Journal v3 snapshot.
- Journal logs.
- Feed snapshot files.
- Recovery journals.
- Quarantined recovery data.
- Offline media.
- Applicable application-owned image caches.

Test reset when:

- SQLite is active.
- Migration is pending.
- Migration failed.
- Database is corrupted.
- Feature flag is disabled after previous activation.
- Background refresh is active.
- Article preparation is active.

Do not claim physical secure deletion from flash storage unless it is actually guaranteed.

The required contract is correct logical deletion and application-owned storage cleanup.

D. P0 — Complete the remaining lifecycle work

Phase 4 left six lifecycle items uninvestigated.

Complete them now:

1. TH-025 — shutdown and pending persistence.
2. TH-026 — foreground/background storage ownership handoff.
3. Concurrent Hive writers.
4. Bookmark removal during active media download.
5. Recovered lifecycle gate with pending reset.
6. Factory reset recovery.

Pay particular attention to restore while Android Workmanager is active.

Restore isolation must be verified across relevant isolates and processes, not only within the UI isolate.

Investigate the late operation recreating the archive lock directory after restore tests complete.

Do not treat bounded teardown retries as a substitute for resolving an application lifecycle leak.

Use deterministic barriers, process tests, controlled ownership handoffs and failure injection.

Ensure background tasks cannot publish stale data after restore, reset or migration.

E. P1 — Reader/writer fairness and flaky tests

The journal fairness test failed once in Linux CI after the previous fairness fix.

The exact root cause remains unverified.

Investigate the failure without weakening its assertions.

Test:

- Reader-heavy workloads.
- Writer-heavy workloads.
- Multiple isolates.
- Multiple processes.
- CPU contention.
- Disk contention.
- Slow fsync.
- Cancellation.
- Process death while holding locks.

Record:

- Reader P95/P99 latency.
- Writer P95/P99 latency.
- Maximum observed wait.
- Timeouts.
- Starvation events.
- Lock acquisition failures.

Distinguish actual bounded guarantees from empirical results.

Also investigate the previously existing timing-dependent tests:

- "app_backup_test" durable restored bookmarks.
- "rss_lifecycle_regression_test" background feed persistence.
- Restore teardown late work.
- Concurrent SQLite migration CI failure.

Replace arbitrary sleeps with explicit synchronization where possible.

Do not claim the CI migration failure's root cause has been established merely because a plausible fix passed subsequent runs.

F. P1 — Complete actual indexed access

The SQLite benchmark demonstrates fast first-page queries.

However, the current application-facing "listRecords()" path can still materialize all metadata.

Audit all production callers.

Introduce targeted queries where they provide meaningful benefits:

- Paginated metadata access.
- Records owned by bookmarks.
- Temporary cache ownership.
- Pending preparation.
- Retry-ready records.
- Source-specific records.
- Tombstoned records.
- Cleanup candidates.

Do not introduce a new user-facing archive feature.

Improve current internal operations.

Avoid full metadata materialization when a bounded query is sufficient.

Maintain existing record identity, epoch, generation, ownership and cleanup semantics.

Do not materialize article bodies during metadata-only operations.

Measure actual application service workloads, not only standalone SQL queries.

G. P1 — Database worker reliability

Review the database worker and transaction coordination.

Validate:

- Worker startup.
- Startup timeout.
- Worker unexpected exit.
- Request cancellation.
- Queue capacity.
- Backpressure.
- Maintenance starvation.
- Transaction timeout.
- Connection shutdown.
- Multiple connections.
- Unknown commit outcomes.
- Worker death between commit and acknowledgement.

Verify that an interrupted worker cannot leave callers waiting forever.

A failed communication after commit may represent an unknown outcome.

Do not report definite failure when a mutation may already be committed.

Verify all pending queues, including callers waiting for queue capacity and transaction admission.

Do not allow unbounded retained requests.

H. P1 — Final application performance

Do not repeat unnecessary storage microbenchmark research.

The previous results already justify SQLite.

Focus on actual user experience.

The reported worst Flutter frame was approximately 746–823 ms in both application candidates.

Investigate the source of those stalls.

Profile:

- Article page initialization.
- HTML preprocessing.
- HTML rendering.
- Image decoding.
- Widget tree construction.
- Feed list initialization.
- JSON decoding.
- Plugin initialization.
- Notification setup.
- Database migration.
- Database query result decoding.
- Garbage collection.

Fix measurable bottlenecks where justified.

Preserve the existing visual design.

Measure with:

- 1K archive records.
- 5K archive records.
- 10K archive records.
- 50K where practical.

Measure:

- Cold startup.
- Warm startup.
- First usable UI.
- Frame P50/P95/P99.
- Janky frame percentage.
- Longest frame.
- Offline article opening.
- Search.
- Feed switching.
- Bookmark creation.
- Peak RAM.
- Steady-state RAM.
- CPU time.

Use realistic mixed workloads.

Preserve the existing fast literal keyword filtering.

Do not add FTS5 as a user-facing feature in this phase.

I. Real device and runtime acceptance

Prepare reproducible release-equivalent test builds for:

- Android journal candidate.
- Android SQLite-enabled candidate.

Use the same version, synthetic dataset and comparable build configuration.

Use isolated test application data.

Do not modify or uninstall the owner's personal Dondurma installation.

Where practical, provide a test application ID or isolated flavor.

Do not claim that a debug/profile build is a production release build.

The owner will perform physical Android acceptance if a physical device is not available to you.

Provide a concise manual test checklist.

Include:

- Fresh installation.
- Existing version upgrade.
- Journal-to-SQLite migration.
- Offline article preservation.
- Bookmark preservation.
- Read-state preservation.
- Feed refresh.
- Background refresh.
- Continuous scrolling.
- Search.
- App restart.
- Force stop and recovery.
- Cache cleanup.
- Backup and restore.
- Factory reset on synthetic data only.

Provide clear commands for collecting performance logs and traces.

Run desktop applications on actual available environments.

Do not report compilation as runtime acceptance.

J. Explicit SQLite-enabled CI matrix

The existing indexed branch CI builds use the default flag configuration.

Add non-publishing verification jobs that explicitly build with:

"--dart-define=DONDURMA_INDEXED_STORAGE=true"

Required platforms:

- Android APK.
- Android AAB.
- Android JDK 17 lint.
- Linux.
- Windows.
- macOS.
- Unsigned iOS.

Preserve default-backend verification where needed.

Run SQLite storage contract and migration tests on native Windows and macOS runners, not only journal tests.

Verify that the resulting build actually selects SQLite and can open its database.

Verify native library packaging.

Verify Apple system SQLite compatibility and relevant SQLite feature support.

Verify the privacy manifest in the final built bundle.

Web must retain an explicitly supported backend and must not accidentally attempt to open native SQLite.

Do not publish artifacts to stores.

Do not alter production signing workflows.

K. Final artifact verification

For every test APK or desktop artifact report:

- Exact source commit.
- Backend flag.
- Build type.
- Architecture.
- File size.
- SHA-256.
- Signing type.
- Test environment.
- Known limitations.

Investigate the unexplained APK size difference from Phase 4 if it remains reproducible.

Do not mistake native SQLite library size for total application size.

Prefer CI artifacts or reproducible local build commands over temporary download servers.

Do not expose personal storage or unrelated files through a download server.

L. Final regression gates

Run both branches independently.

Required:

- Flutter analyze.
- Complete Flutter test suite.
- Coverage.
- Formatting delta.
- Native lock tests.
- Storage contract tests.
- Migration tests.
- Restore tests.
- Regex tests.
- Lifecycle tests.
- Factory reset tests.
- Application startup tests.

Repeat critical concurrency, migration and recovery tests 20 times.

Run the real-process journal kill loop.

Run equivalent real-process SQLite mutation and migration kill loops.

Record acknowledged operations and verify that none disappear.

A passing migration kill loop alone does not verify all ordinary SQLite mutation paths.

Preserve all raw evidence.

Re-run the exact final functional candidate through CI.

Ensure the indexed branch incorporates every final hardening fix.

Do not merge either branch into main.

Positive prompt

- Finish existing work.
- Preserve the selected SQLite architecture.
- Protect every user's existing data.
- Preserve offline reading.
- Make backend identity durable.
- Fail closed on unknown storage states.
- Prevent accidental storage fallback.
- Verify migration and reset thoroughly.
- Complete remaining lifecycle fixes.
- Use indexed and bounded queries.
- Keep article bodies lazily loaded.
- Keep the UI responsive.
- Investigate real frame stalls.
- Fix root causes of flaky tests.
- Verify actual SQLite-enabled binaries.
- Use deterministic tests.
- Use real process termination.
- Provide reproducible evidence.
- Report numerical results.
- Maintain separate logical commits.
- Document limitations honestly.

Negative prompt

- Do not restart broad architecture research.
- Do not replace SQLite with another backend without a demonstrated blocking defect and owner approval.
- Do not redesign the application.
- Do not introduce unrelated features.
- Do not add mandatory cloud services or accounts.
- Do not remove offline functionality.
- Do not overwrite an unsupported database.
- Do not treat an unavailable database as an empty archive.
- Do not silently fall back to journal after SQLite activation.
- Do not leave inactive storage behind after factory reset.
- Do not claim lossless downgrade without evidence.
- Do not weaken transaction durability.
- Do not bypass lifecycle fences.
- Do not ignore unknown commit outcomes.
- Do not use unlimited queues.
- Do not hide background task leaks through test teardown retries.
- Do not weaken failing assertions.
- Do not increase timeouts merely to make tests green.
- Do not report default-flag builds as SQLite-enabled builds.
- Do not claim emulator testing is physical device testing.
- Do not claim compilation proves runtime reliability.
- Do not fabricate FPS, RAM, CPU or battery measurements.
- Do not modify the owner's personal installation.
- Do not merge into main.
- Do not create tags or production releases.
- Do not publish to stores.

Final deliverables

Create or update:

- "PHASE5-TASK.md"
- "PHASE5-FINAL-REPORT.md"
- "STORAGE-ACTIVATION-POLICY.md"
- "FINAL-MIGRATION-VERIFICATION.md"
- "LIFECYCLE-ACCEPTANCE.md"
- "REAL-DEVICE-TEST-CHECKLIST.md"
- "PERFORMANCE-ACCEPTANCE.md"
- "PLATFORM-MATRIX.md"
- "REMAINING-RISKS.md"

Return a Turkish report including:

1. Final branch and commit SHAs.
2. Independently identified problems reproduced.
3. All implemented fixes.
4. Backend activation policy.
5. Migration and rollback behavior.
6. Factory reset verification.
7. Remaining lifecycle issue status.
8. Database worker verification.
9. Flaky test investigation.
10. Actual application performance.
11. Before/after startup measurements.
12. Frame timing results.
13. RAM and CPU results.
14. SQLite-enabled CI results.
15. Platform runtime results.
16. Test counts and coverage.
17. Process termination results.
18. Test artifact details.
19. Manual device testing checklist.
20. Remaining release blockers.

Provide independent verdicts for:

- Hardening correctness.
- SQLite correctness.
- Migration safety.
- Lifecycle correctness.
- User experience.
- Physical device acceptance.
- Merge readiness.
- Production release readiness.

Use READY, READY WITH LIMITATIONS, PARTIALLY COMPLETE, BLOCKED or NOT READY.

Do not conceal failures behind an overall PASS.

Final execution order

1. Revalidate both branches.
2. Fix backend identity and unsupported schema protection.
3. Complete migration and factory reset verification.
4. Complete the six remaining lifecycle investigations.
5. Investigate unresolved flaky tests.
6. Optimize targeted production indexed queries.
7. Verify database worker reliability.
8. Profile remaining user-visible stalls.
9. Execute explicit SQLite-enabled CI.
10. Prepare isolated release-equivalent test builds.
11. Run final quality gates.
12. Push both branches.
13. Return the final acceptance report.

This is a finishing and acceptance sprint.

Avoid unnecessary scope expansion.

The objective is a verified, merge-ready Dondurma candidate with the selected SQLite architecture, excellent real-world performance and reliable user data preservation.

Production activation, main merge and release remain subject to explicit owner approval.
```
