# Son çapraz platform kabulü ve merge hazırlığı (görev ve kontrol listesi)

Sahibin 2026-12-17 tarihli görevi. Kapsam: D-4 ve D-5'i düzeltmek, D-3'e küçük bir düzeltme mümkün mü bakmak, platform kabullerini çalışma zamanında koşmak ve merge'e hazır bir aday hazırlamak. Yeni bir sağlamlaştırma, mimari ya da optimizasyon sprinti yok. Main merge, tag, sürüm artırma, release ve mağaza gönderimi yok. Üretim imzasına ve SQLite üretim aktivasyonuna dokunulmuyor.

Başlangıç (doğrulandı): `feat/technical-hardening` `08ea53a`, `feat/indexed-storage` `1d2adc8` (hardening'in tamamını içeriyor), `main` `36636e6`.

Ortam kararları:

- **Linux:** yerel makinede, release derlemesi, başsız iç içe KWin (`kwin_wayland --virtual`) içinde, ayrı bir `HOME`/XDG veri dizini ile.
- **Windows, macOS, iOS Simulator:** yerelde ortam yok (VM, SSH hostu ya da Wine yok). Sahip, GitHub'ın barındırdığı runner'ların kullanılmasını onayladı: yalnız `workflow_dispatch` ile tetiklenen, yayın yapmayan bir workflow. Sonuçlar "CI VM, fiziksel cihaz değil" diye etiketlenir.
- **Web:** yerelde Chromium/Firefox, ayrı tarayıcı profiliyle.
- **Android:** bağlı fiziksel test telefonu, yalnız `io.devopen.dondurma.acceptance`. Sahibin istediği "şarjdayken ekran açık" ayarı korunur.

Kanıtlar `~/dondurma-acceptance/final-acceptance/` altına, raporlar `docs/technical-hardening/` altına gider.

## Kontrol listesi

- [ ] Görev dokümanı commit edildi
- [ ] Android rapor ZIP'i (`dondurma-final-android-acceptance-reports.zip`), son durumun kontrolü
- [ ] D-4: Unicode eşleme politikası yazıldı, önce düşen testler, düzeltme, benchmark (EN/TR/ES önce ve sonra)
- [ ] D-5: BACK hiyerarşisi, deterministik testler
- [ ] D-3: küçük, izole bir düzeltme mümkün mü incelendi; sonuç
- [ ] Hardening → indexed merge; host kalite kapıları (analyze, tam test, bayrak açık ve kapalı, kontrat, migrasyon, worker, yedek, anahtar kelime, navigasyon, Android native)
- [ ] Android: düzeltilmiş APK'lar, hedefli regresyon (D-4, D-5, D-1, D-2, migrasyon, arka plan yenileme, çevrimdışı)
- [ ] Linux çalışma zamanı kabulü
- [ ] Windows çalışma zamanı kabulü (GitHub runner)
- [ ] macOS çalışma zamanı kabulü (GitHub runner)
- [ ] iOS Simulator çalışma zamanı kabulü (GitHub runner)
- [ ] Web çalışma zamanı kabulü
- [ ] Beş CI workflow'u yeşil; altyapı ve kod hataları ayrıldı
- [ ] main..indexed salt okunur incelemesi
- [ ] Teslimler: `FINAL-CROSS-PLATFORM-ACCEPTANCE.md`, `FINAL-PLATFORM-MATRIX.md`, `D4-D5-RESOLUTION-REPORT.md`, `FINAL-MERGE-READINESS.md`, `RELEASE-CHECKLIST.md`, `RELEASE-NOTES-DRAFT.md`
- [ ] Dallar push edildi, Türkçe son rapor verildi

## Görev metni (özet; asıl metin sahibin 2026-12-17 mesajında)

### 1. Mission

Act as a Senior Flutter Engineer, Cross-Platform QA Engineer and Release Engineer. The technical hardening, SQLite migration and Android physical-device defect-resolution phases are complete. Do not start another broad hardening, architecture research or performance optimization sprint. The remaining objective is to complete cross-platform runtime acceptance, resolve the two remaining confirmed minor defects and prepare a merge-ready candidate.

### 2. Current baseline

`feat/technical-hardening` `08ea53a`; `feat/indexed-storage` `1d2adc8`. Hardening: 1,300 passing tests. Indexed: 1,383 passing tests. All five latest CI workflows passed. D-1 fixed, D-2 fixed, Android physical-device acceptance PASS WITH LIMITATIONS. Revalidate the actual Git state before starting. Preserve the selected SQLite architecture and every previously verified improvement. Save this task and its execution checklist in the repository.

### 3. Preserve and package existing Android evidence

Do not repeat the entire Android acceptance campaign. Collect the latest reports from `~/dondurma-acceptance/physical-device-results/defect-resolution/reports/`:

- PHYSICAL-DEVICE-DEFECT-RESOLUTION.md
- PHYSICAL-DEVICE-REACCEPTANCE-REPORT.md
- PHYSICAL-DEVICE-REACCEPTANCE-MATRIX.csv
- D1-MEMORY-ROOT-CAUSE-REPORT.md
- D1-MEMORY-BEFORE-AFTER.json
- D2-BACKUP-ROUNDTRIP-REPORT.md

Package them into `dondurma-final-android-acceptance-reports.zip`. Verify that they are the latest post-fix reports, not the December 13 failure reports. Include relevant sanitized raw measurement data. No signing keys, personal information or unrelated device files.

### 4. Resolve D-4 — Turkish keyword matching

Turkish dotted and dotless I do not match correctly in keyword filtering (İstanbul / istanbul / İSTANBUL; ILIK / ılık; İZMİR / izmir). Investigate the literal keyword scanner and regex paths. Define and document an explicit Unicode matching policy before implementing.

Requirements:

- Correct Turkish case matching.
- English and Spanish behavior preserved.
- Existing valid regex semantics preserved.
- Title-only matching preserved.
- Global and per-feed rules preserved.
- Exclusion and only-show rules preserved.
- Regex budgets preserved.
- Literal fast path preserved.
- No unexpected cross-language matches.
- Do not silently change existing regex meaning.

Also:

- Add regression tests that fail before and pass after.
- Benchmark EN, TR and ES workloads before and after.
- Verify on the physical Android phone.

### 5. Resolve D-5 — Android BACK navigation

With search open, BACK exits the app. The expected order is:

1. Dismiss the keyboard when appropriate.
2. Close search.
3. Close the article, dialog or nested screen.
4. Exit only when nothing higher remains.

Respect predictive back and Flutter conventions. Preserve normal exit. Do not prevent Activity destruction.

Test cases:

- Keyboard visible.
- Keyboard hidden.
- Active results.
- Different sections.
- Nested article.
- Repeated BACK.
- Normal exit and recreation.
- Desktop Escape and Ctrl+F.

Deterministic regression tests plus physical-device verification.

### 6. D-3 — Acceptance widget limitation

Check whether the acceptance-only widget ClassNotFoundException can be fixed with a small, isolated configuration change. Do not redesign widgets, suppress real production errors or modify the production identity.

If it can be fixed, verify:

- Widget install.
- Widget update.
- App restart.
- Feed refresh.
- Widget interaction.

Otherwise keep it as a documented limitation.

### 7. Linux runtime acceptance

Release build with `--dart-define=DONDURMA_INDEXED_STORAGE=true`, isolated data directory, owner data untouched.

Test:

- Clean install and start.
- Journal→SQLite upgrade and real SQLite activation.
- 1K/5K synthetic bookmarks.
- Subscriptions and refresh.
- Article open.
- Offline reading.
- Bookmarks and tags.
- Search.
- Keyword filters.
- Sorting and categories.
- Backup export/restore.
- Cache cleanup.
- Factory reset.
- Shutdown/restart.
- Window resize.
- Shortcuts.
- Focus Read Mode.
- Ctrl+F/Escape.
- Single instance.
- Repeated launches.
- Resource cleanup.

Measure startup, steady and peak RAM, and CPU. Capture screenshots and logs. Use an isolated graphical environment. Compilation alone is not enough.

### 8. Windows runtime acceptance

Inspect environments first. On an authorized Windows host or VM, run the SQLite-enabled release app and the same core scenarios as Linux.

Additionally verify:

- Native SQLite packaging.
- File locking.
- Migration.
- File handle release.
- Backup file selection.
- Unicode paths.
- Single-instance activation.
- Window focus.
- Shutdown/restart.

Wine is supplemental only. With no native Windows, report BLOCKED with commands and a checklist.

### 9. macOS runtime acceptance

In an authorized macOS environment, verify:

- System SQLite compatibility.
- Native DB.
- WAL recovery.
- Migration.
- Start/stop.
- File picker.
- Backup/restore.
- Offline reading.
- Bookmarks and tags.
- Shortcuts.
- Multiple launches.
- Resource cleanup.
- Privacy manifest packaging.

Verify native APIs against the real bundle. Otherwise BLOCKED. CI build success does not prove runtime correctness.

### 10. iOS runtime acceptance

On a simulator or physical device, verify:

- Clean start.
- SQLite activation.
- Migration.
- Bookmark preservation.
- Offline open.
- Backup/restore.
- File picker.
- Background and foreground.
- Lifecycle cleanup.
- Widget where supported.
- Privacy manifest.

Distinguish simulator from device. Otherwise BLOCKED. Do not bypass Apple signing.

### 11. Web runtime acceptance

Release web in an isolated browser. Verify:

- The SQLite flag does not activate native SQLite code.
- The web storage backend works.
- Startup.
- Feed reading within CORS limits.
- Bookmarks.
- Search.
- Settings persistence.
- Backup/restore.
- Reload recovery.
- Console errors.

Document web limitations. No new web features.

### 12. Targeted Android regression verification

Rebuild acceptance APKs with the existing test certificate. Only `io.devopen.dondurma.acceptance`; production untouched.

Verify:

- D-4.
- D-5.
- D-1 memory on recreation.
- D-2 Save to device → Restore.
- Journal→SQLite migration.
- Background refresh.
- Offline reading.

Targeted, not a full repeat. Preserve the owner's screen-on charging setting.

### 13. Final CI verification

Common fixes go to `feat/technical-hardening`, then merge into `feat/indexed-storage`, as separate logical commits.

Run:

- Analyze.
- Full suites.
- SQLite flag on and off.
- Native storage contracts.
- Migration.
- Worker lifecycle.
- Backup regression.
- Keyword.
- Navigation.
- Android native tests.
- All five non-publishing workflows.

Separate infrastructure from code failures. Do not weaken assertions. Verify that indexed contains every hardening commit. Push.

### 14. Release and merge readiness review

Read-only review of main..indexed. Check for:

- Credentials or keys.
- Leftover diagnostics.
- Unintended dependencies.
- Obsolete acceptance artifacts.
- Store publishing triggers.
- Merge conflicts.
- Undocumented migration behavior.
- Uncontrolled storage fallback.
- Unresolved P0 or P1 defects.

Produce:

- A merge strategy.
- A review of the production SQLite activation and forward-compatible rollback policy.
- Draft release notes and a release checklist.
- A review of signing and store-secret requirements without exposing values.

Without explicit owner approval, do not activate SQLite in production, merge to main, change the version or publish.

### Negative constraints (summary)

- No broad optimization or redesign.
- No SQLite replacement.
- No unrelated features.
- No unnecessary keyword-engine rewrite.
- No silent regex semantics change.
- No EN/ES locale bugs.
- Do not prevent Activity recreation.
- Do not reopen resolved defects without new evidence.
- No long Android repeats.
- Do not touch owner app installs.
- No fabricated runtime results.
- Compilation is not runtime.
- Do not claim unavailable platforms passed.
- Do not disable security protections.
- Do not expose signing credentials.
- No main merge, version bump, tags, releases or store submissions.

### Final deliverables

Files:

- `FINAL-CROSS-PLATFORM-ACCEPTANCE.md`
- `FINAL-PLATFORM-MATRIX.md`
- `D4-D5-RESOLUTION-REPORT.md`
- `FINAL-MERGE-READINESS.md`
- `RELEASE-CHECKLIST.md`
- `RELEASE-NOTES-DRAFT.md`
- `dondurma-final-android-acceptance-reports.zip`

Turkish final report items:

1. Start and final SHAs.
2. D-4/D-5 causes and fixes.
3. D-3 status.
4. Android targeted regression.
5. Linux.
6. Windows.
7. macOS.
8. iOS.
9. Web.
10. Startup/RAM/CPU.
11. Migration and data integrity.
12. Test counts and CI links.
13. Screenshots and evidence paths.
14. Remaining risks.
15. Unavailable environments.
16. Merge strategy.
17. Remaining release requirements.

Verdicts (PASS / PASS WITH LIMITATIONS / FAIL / BLOCKED / NOT TESTED) for:

- Android, Linux, Windows, macOS, iOS, Web.
- SQLite migration, data integrity, performance.
- Merge readiness.
- Production release readiness.

If a platform is unavailable, continue the other work and do not retry repeatedly. Stop after the final report.
