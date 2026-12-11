# Phase 4 son rapor

[Teknik sağlamlaştırma dizini](README.md) · [Görev ve kontrol listesi](PHASE4-TASK.md) · [Doğruluk matrisi](FINAL-CORRECTNESS-MATRIX.md)

Tarih: 2026-12-11. Ortam: Linux x86_64 geliştirici makinesi (i7-13650HX, NVMe, btrfs), başsız Android emülatörü, GitHub Actions. Fiziksel cihaz yok; Windows ve macOS makinesi yok.

## Kararlar

| Konu | Karar |
|---|---|
| `feat/technical-hardening` (journal, restore, regex, Hive, gizlilik, masaüstü odak) | **READY WITH LIMITATIONS** |
| `feat/indexed-storage` (SQLite arşivi + göç) | **PARTIALLY COMPLETE**: aday uygulandı, testli ve ölçüldü; bayrak kapalı; cihazda yalnız emülatör; üretimde etkinleştirme kararı sahibine ait |
| Faz D (yaşam döngüsü kalanları) | **PARTIALLY COMPLETE**: 2 masaüstü odak hatası düzeltildi (ve düzeltmenin incelemede bulunan gerilemesi), Windows tek-örnek değiştirildi ama doğrulanmadı, 1 madde belgelendi, 6 madde incelenmedi |
| Yayın | **BLOCKED** (Phase 2'den beri: store secret'ları ve üretim imzası yok; bu fazda dokunulmadı) |

Sınırlar özetle:

- Fiziksel cihazda hiçbir şey ölçülmedi.
- Windows ve macOS'ta yalnız CI derlemesi ve testleri koştu.
- Release AOT ölçümü yok.
- Okur/yazar adilliği (A.1) yük altında doğrulanmadı: testi CI'da bir kez düştü, yerelde üretilemedi.

## 1–4. Dallar, commit'ler, bağlantılar

| | |
|---|---|
| Başlangıç | `feat/technical-hardening` @ `9c5b555` (push edildi) |
| Son sağlamlaştırma commit'i | `feat/technical-hardening` @ bu raporu içeren commit (aşağıdaki listeye bakın) |
| Son dizinli depolama commit'i | `feat/indexed-storage` @ sağlamlaştırma dalının son merge'ü |
| Bağlantılar | https://github.com/DevOpen-io/dondurma-rss-reader/tree/feat/technical-hardening · https://github.com/DevOpen-io/dondurma-rss-reader/tree/feat/indexed-storage |

`main`'e merge, force push, tag, release ve sürüm artırma **yapılmadı**.

## 5–8. Sorunlar

Tam liste ve kanıtlar: [FINAL-CORRECTNESS-MATRIX.md](FINAL-CORRECTNESS-MATRIX.md).

**Yeniden üretilip düzeltilenler:**

- Tam ama bozuk journal çerçevesinin sessizce kesilmesi (onaylı yazım kaybı)
- Yazar akışının okuru aç bırakması (Windows CI'da görüldü)
- Başarısız geri yükleme kurtarmasında yazılabilir açılış
- Bozuk geri yükleme kaydının silinmesi
- Regex karar çakışması
- Geçici regex sonuçlarıyla karar
- TH-029
- Liste anlık görüntüsü yazım/temizleme yarışı (Phase 4 H'nin kendi gerilemesi)
- Ctrl+F → Esc sonrası ölü kısayollar
- Gizli panellerin Tab ile odak alması
- Bu düzeltmenin yol açtığı gerileme: arama odaklıyken Focus Read Mode → Esc (`1ee542d`)

**Değiştirilen ama yeniden üretilmeyen ve çalışma zamanında doğrulanmayan:** Windows tek-örnek pencere bulma (yalnız CI derlemesi).

**Yeniden üretilemeyen / incelenmeyen:** Matristeki "NOT INVESTIGATED" satırları (TH-025, TH-026, eşzamanlı Hive yazarları, medya indirirken yer imi kaldırma, yaşam döngüsü kapısı + bekleyen sıfırlama, fabrika ayarı kurtarması).

**Kalan riskler:**

- Masaüstünde `runApp` öncesi bir hata (örneğin Hive açılamazsa) kullanıcıya görünmez.
- Toplu yer imi içe aktarmada `unknown` sonuç yeniden denenmiyor.
- Adillik testi yük altında olasılıksal.
- Restore teardown'ında kaynağı belirlenmemiş geç bir kilit işi var.
- Dizinli arşivden eski sürüme dönüş kayıpsız değil.
- Fiziksel cihaz ve masaüstü çalışma zamanı doğrulanmadı.

## 9–12. Doğrulamalar

- **Geri yükleme:** [RESTORE-INTEGRITY-REPORT.md](RESTORE-INTEGRITY-REPORT.md). Açık kurtarma durumları ve kurtarma ekranı var; bozuk kayıt korunuyor; yalıtım süreç içi. Gerçek süreç öldürme testi geçti.
- **Regex:** [REGEX-CORRECTNESS-REPORT.md](REGEX-CORRECTNESS-REPORT.md). Tam anahtar, tam yerleşim, sınırlı kuyruk, worker arızaları. UI donması TR 131 → 11 ms.
- **Journal kurtarma:** [JOURNAL-INTEGRITY-REPORT.md](JOURNAL-INTEGRITY-REPORT.md). Yırtık ile bozuk ayrıldı; bozuk journal otomatik silinmiyor. SIGKILL 20/20 tur (5.488 onay) ve son kodda yeniden 20/20 tur (5.989 onay); kayıp 0.
- **Okur/yazar adilliği:** Aynı rapor. Okur sınırlı bekler, sonra özel kapıyla öne geçer; aynı isolate'teki yazarlar bekleyen okura yol verir. **Yük altında doğrulanmadı:** adillik testi Linux CI'da bir kez düştü ve yerelde üretilemedi (dört yük koşulunda 80 tekil koşu, 2 çekirdekte 3 tam suite).

## 13–18. Mimari (dal `feat/indexed-storage`)

- **Karşılaştırma:** [INDEXED-STORAGE-COMPARISON.md](https://github.com/DevOpen-io/dondurma-rss-reader/blob/feat/indexed-storage/docs/technical-hardening/INDEXED-STORAGE-COMPARISON.md). Beş aday aynı veri ve dayanıklılıkla, 100 → 100k.
- **Seçilen:** Doğrudan SQLite (`sqlite3` 3.9.3), WAL + `synchronous=FULL`, arşiv başına çalışan isolate. Gerekçe ve şema: [ADR-003](https://github.com/DevOpen-io/dondurma-rss-reader/blob/feat/indexed-storage/docs/technical-hardening/ADR-003-indexed-storage.md).
- **Şema (v1):** `meta`, `records` (meta JSON + indeksli sütunlar), `bodies` (FK, cascade), `seen`, `quarantine`.
- **Göç protokolü:** Akışla okuma; ayrı veritabanı; kayıt, damga, karantina ve epoch karşılaştırması; `integrity_check`; atomik ad değiştirme. Kaynak yalnız etkinleştirmeden sonra silinir.
- **Hata enjeksiyonu:** Göç sırasında gerçek SIGKILL 20/20 tur, son indeksli başlıkta yeniden 20/20; kayıp yok. 11 göç testi, 20/20 tekrar. Ayrıntı: [STORAGE-MIGRATION-VERIFICATION.md](https://github.com/DevOpen-io/dondurma-rss-reader/blob/feat/indexed-storage/docs/technical-hardening/STORAGE-MIGRATION-VERIFICATION.md).
- **Geri dönüş politikası:** Eski sürüme dönüş kayıpsız **değil**: etkinleştirmeden sonra journal kaynağı silinir, eski sürüm boş arşiv görür. Bayrak kapalı olduğu sürece hiçbir kullanıcı göç etmez.

## 19–27. Performans

### Ana karşılaştırma tablosu (host JIT, `flutter test`)

Kaynaklar:

- "Özgün JSON": Phase 2 ölçümü, [ADR-001](ADR-001-storage-body-separation.md). Aynı makine ve aynı veri üreticisi, farklı bench dosyası. 50k ve 100k orada atlanmıştı.
- Diğer sütunlar: [INDEXED-STORAGE-COMPARISON.md](https://github.com/DevOpen-io/dondurma-rss-reader/blob/feat/indexed-storage/docs/technical-hardening/INDEXED-STORAGE-COMPARISON.md).
- Drift sütunu aynı isolate modudur.
- **İlk liste** satırında özgün JSON için "listeleme" ölçümü kullanıldı; bu, ilk 50 kayıt değil tüm kayıtlar demektir, bu yüzden eşdeğer iş değildir.

| Metrik | Kayıt | Özgün JSON | Sertleştirilmiş journal | SQLite | Drift | Seçilen (SQLite) |
|---|---:|---:|---:|---:|---:|---:|
| İlk liste / ilk sayfa | 1K | 81,8 ms (tüm liste) | 207,2 ms | 4,8 ms | 8,7 ms | 4,8 ms |
| | 10K | 1.101 ms (tüm liste) | 1.599 ms | 5,4 ms | 9,7 ms | 5,4 ms |
| | 50K | atlandı | 8.304 ms | 5,4 ms | 10,2 ms | 5,4 ms |
| | 100K | atlandı | ölçülmedi | 5,4 ms | 9,9 ms | 5,4 ms |
| Tek kalıcı güncelleme (medyan) | 1K | 247,9 ms | 1,11 ms | 1,07 ms | 1,17 ms | 1,07 ms |
| | 10K | 2.367 ms | 1,10 ms | 0,95 ms | 1,07 ms | 0,95 ms |
| | 50K | atlandı | 1,07 ms | 1,09 ms | 1,04 ms | 1,09 ms |
| | 100K | atlandı | ölçülmedi | 1,03 ms | 1,01 ms | 1,03 ms |
| Soğuk tek kayıt okuma | 1K | 216,6 ms | 154,1 ms | 0,80 ms | 2,80 ms | 0,80 ms |
| | 10K | 1.493 ms | 1.466,8 ms | 1,12 ms | 1,96 ms | 1,12 ms |
| | 50K | atlandı | 8.705 ms | 1,76 ms | 2,00 ms | 1,76 ms |
| | 100K | atlandı | ölçülmedi | 1,52 ms | 2,07 ms | 1,52 ms |
| Bellek artışı, ilk sayfa sonrası | 1K | ölçülmedi | 102,8 MB | 0,1 MB | −4,1 MB (gürültü) | 0,1 MB |
| | 10K | ölçülmedi | 391,7 MB | 0,1 MB | 0,2 MB | 0,1 MB |
| | 50K | ölçülmedi | 3.541 MB | 0,1 MB | 0,3 MB | 0,1 MB |
| | 100K | ölçülmedi | ölçülmedi | 0,1 MB | 0,3 MB | 0,1 MB |
| Disk | 1K | 21,1 MB | 21 MB | 23 MB | 23 MB | 23 MB |
| | 10K | 214 MB | 214 MB | 236 MB | 234 MB | 236 MB |
| | 50K | atlandı | 1.079 MB | 1.182 MB | 1.175 MB | 1.182 MB |
| | 100K | atlandı | ölçülmedi | 2.359 MB | 2.344 MB | 2.359 MB |
| Göç süresi (journal → SQLite) | 1K / 10K / 50K | — | — | — | — | 0,6 / 5,8 / 30,6 sn |

Ayrı ortamlar:

- **Release AOT:** ölçülmedi.
- **Emülatör (profil AOT, x86_64):** yalnız 5.000 kayıtlık arşiv. Liste kullanılabilir medyanı journal 586 ms, SQLite 629 ms. Tepe RSS 620–649 MB / 527–542 MB. [USER-EXPERIENCE-PERFORMANCE.md](USER-EXPERIENCE-PERFORMANCE.md).
- **Fiziksel cihaz:** ölçülmedi.

### 19–27 özet

| Madde | Sonuç |
|---|---|
| 19 Açılış | Emülatör `am start` ~1,1 sn iki derlemede; liste ~0,6 sn. Arşiv açılış yolunda değil (liste ayrı dosyadan) |
| 20 Makale açma | Emülatör: ilk kare 12–14 ms (arşivden ve listeden) |
| 21 Arama | Mevcut arama değişmedi (bellekte alt dize). FTS5 değerlendirmesi (yalnız indeksli dal): Dart'ta küçük harfe çevrilmiş metin üzerinde trigram, karşılaştırılabilen 15 sorgunun 15'inde mevcut aramayla birebir aynı sonuç; 16. sorgu 2 karakterli (`ek`), trigram'ın altında, tarama gerektirir. 100k'da meta arama 7,7 ms, Dart taraması 139 ms. Ham FTS5 ve `LIKE` Türkçe `İ` ve büyük harf sorgularında farklı sonuç verir |
| 22 UI kare | Emülatör sürekli kaydırma p50 10,8 / 11,1 ms; build p99 ~4,5 ms; en kötü kare 746–823 ms (iki derlemede, sayfa yüklenirken) |
| 23 RAM | Journal arşivi tamamen bellekte (50k: +3,5 GB host). SQLite ~sabit. Emülatörde 5k arşivle tepe RSS −100 MB |
| 24 CPU | Ölçülmedi |
| 25 Yazım büyütmesi | Tek güncelleme: özgün JSON tüm dosyayı yazıyordu (1k'da 21 MB); journal ve SQLite yalnız değişikliği (fsync'e bağlı ~1 ms). Hive liste anlık görüntüsü 100 döngüde 78,8 MB → 4,95 MB ([HIVE-GROWTH-ANALYSIS.md](HIVE-GROWTH-ANALYSIS.md)) |
| 26 Depolama boyutu | SQLite journal'dan ~%10 büyük (10k: 236 / 214 MB) |
| 27 İkili boyut | arm64 profile APK: +1,73 MB `libsqlite3.so`; Dart kodu bayrak kapalıyken ağaçtan atılıyor. APK dosya boyutu farkı 5,15 MB; 3,4 MB'ı içerikle açıklanamadı, incelenmedi ([ham](benchmarks/phase4/android/apk_size_arm64_profile.txt)) |

## 28. Hive büyümesi

[HIVE-GROWTH-ANALYSIS.md](HIVE-GROWTH-ANALYSIS.md). 100 gerçek değişiklik döngüsünde:

| | Önce (Hive içinde) | Sonra (ayrı dosya) |
|---|---:|---:|
| Dosya boyutu (tepe) | 78,8 MB | 4,95 MB |
| Açılış | 203 ms | 23 ms |
| UI donması | 24 ms | 10,7 ms |

## 29. Gizlilik bildirimi

[APPLE-PRIVACY-AUDIT.md](APPLE-PRIVACY-AUDIT.md).

- İçerik: iOS ve macOS `PrivacyInfo.xcprivacy`; izleme yok, alan adı yok, veri toplama yok; `FileTimestamp` C617.1.
- CI'da bildirimin `Runner.app` ve macOS paketinde bulunduğu doğrulandı.
- App Store Connect'e gönderilmedi.

## 30–31. Platform ve CI

[PLATFORM-MATRIX.md](PLATFORM-MATRIX.md). CI koşuları:

| Dal / commit | Branch verification | Desktop builds |
|---|---|---|
| hardening `9c5b555` | PASS (Android yeniden denemede) | PASS |
| hardening `faa5b78` | PASS | PASS (Windows adillik düzeltmesi dahil) |
| hardening `26d4cc9` | PASS | 1. deneme FAIL (analyze-test: adillik testi), yeniden çalıştırma PASS |
| hardening `787d162` | PASS | PASS |
| indexed `087b7cd` | PASS | FAIL: analyze-test, "two isolates migrating at once" → `bc46d80` (bir yol düzeltildi, CI yolu kanıtlanmadı) |
| indexed son başlık | Bu commit'ten sonra koşar; sonuç teslim mesajında | |
| indexed `8b967b9` | PASS | FAIL: analyze, Drift prototipi → `039b2b3` ile düzeltildi |
| indexed `cdbacb7` | PASS | PASS |

## 32–34. Testler

| | Sağlamlaştırma | Dizinli |
|---|---:|---:|
| Tam suite (yerel) | 1.275 geçti, 0 başarısız (`ef9f7a1`) | 1.309 geçti, 0 başarısız (`cdbacb7`) |
| Satır kapsamı (`flutter test --coverage`) | %78,3 (12.538 / 16.007 satır) | ölçülmedi |

**20× tekrar (yerel):**

| Test dosyası | Sonuç |
|---|---|
| `journal_visibility_test` | 20/20 |
| `journal_recovery_test` | 20/20 |
| `storage_contract_test` | 20/20 |
| `indexed_migration_test` | 20/20 |
| `regex_correctness_test` | 20/20 |
| `restore_transaction_test` | 19/20 (teardown) → düzeltmeden sonra 20/20 |
| `desktop_nav_selection_test` | 20/20 (`1ee542d` sonrası yeniden 20/20) |
| `feed_snapshot_write_test` | 20/20 |

**Kararsız:**

- `journal_visibility_test` "a stream of writers does not starve a reader": Linux CI tam suite'te 1 başarısızlık (koşu `48676860468`, `e908ac3` sonrası). `e908ac3` öncesi yerel tam suite'te 5 koşuda 1. Sonrasında yerelde 0 başarısızlık: dört koşulda (tek çekirdek, CPU yükü, diskte geçici dizin, disk + fsync + CPU yükü) 20'şer tekil koşu ve 2 çekirdekte 3 tam suite.
- Önceden var olan, sabit beklemeye dayanan iki test tam suite 2 çekirdekte koşulunca düştü:
  - `app_backup_test` "restored bookmarks get a durable record and no download": 3 koşuda 2 (`Future.delayed(300 ms)` sonrası kontrol).
  - `rss_lifecycle_regression_test` "a background pass persists whole feeds too": 3 koşuda 1.
  - Normal yerel koşuda ve CI'da geçiyorlar. Bu fazda değiştirilmediler.

## 35. Elle doğrulama gerekenler

1. Fiziksel Android cihazda: açılış, kaydırma, arşivden makale açma, arka plan yenilemesi (Workmanager isolate'i ile ön plan yarışı).
2. Windows'ta: ikinci örneğin, Türkçe arayüzde ilk pencereyi öne getirmesi.
3. macOS ve iOS'ta: uygulamanın açılması; indeksli derlemede sistem SQLite ile göç.
4. Bozuk geri yükleme kaydıyla açılış (kurtarma ekranı) gerçek cihazda.
5. Masaüstünde Ctrl+F → Esc → Ctrl+R ve Focus Read Mode'da Tab.

## 36. Bağımlılık değişiklikleri

- `feat/technical-hardening`: yok. Görevde istendiği gibi ilgisiz `pubspec.lock` yükseltmesi uygulanmadı.
- `feat/indexed-storage`: `sqlite3` 3.9.3. `pubspec.lock`'ta yalnız bu paket değişti. Drift yalnız ayrı prototip paketinde (`tool/prototypes/drift_bench`), uygulamaya girmedi.

## 37. Commit listesi

`feat/technical-hardening` (`9c5b555` sonrası):

```
c712a73 docs: Phase 4 task (verbatim) and execution checklist
f5c81c1 fix(storage): fail closed on damaged journals; bounded reader fairness
5f1d5d3 fix(restore): explicit recovery states, recovery screen, restore isolation
f92ee6e fix(filter): collision-safe regex verdicts, complete settlement, bounded worker
f2894a3 docs: Phase 4 checklist progress
5a64d18 fix(lifecycle): a reset during a new subscription's claim voids the add (TH-029)
15f5dbf perf(startup): the list snapshot leaves feeds.hive for its own file (Phase 4 H)
e032ec4 feat(apple): privacy manifest for iOS and macOS (file timestamps, C617.1)
5ab047e fix(startup): serialize list snapshot file writes and clears
e908ac3 fix(storage): queued writers let waiting readers of their isolate in first
3efe25b tool(device): frame harness seeds a durable archive, scrolls the whole paged list, opens an archived article, reports memory
faa5b78 test(restore): bounded retry when deleting the test directory
844f248 fix(desktop): Escape keeps focus in the shell; collapsed panes take no focus
26d4cc9 fix(windows): find the running instance by window class and executable, not title
1ee542d fix(desktop): a pane that collapses gives its focus back to the shell
ef9f7a1 test(journal): the starvation test reports how many writes each read saw
```

Ardından bu raporların commit'i.

`feat/indexed-storage` (yalnız bu dalda; ayrıca sağlamlaştırma dalının merge'leri):

```
193c12c build(deps): add sqlite3 for the indexed storage candidate (feature branch only)
f8057c8 feat(storage): indexed (SQLite) archive candidate behind ArticleRecordStore
e9b47c3 bench(storage): equivalent-operation comparison of five candidates, 100-100k
47f8a79 feat(storage): verified, recoverable migration to the indexed archive
deba4df build(apple): indexed archive uses the system SQLite on iOS/macOS
32b5dd0 bench(device): emulator UX runs, journal vs indexed with a 5,000-article archive
039b2b3 build(analysis): leave the Drift prototype package out of the app's analysis
becabe4 bench(search): FTS5 evaluation, parity with the current substring search, 1k-100k
```

## Yeniden üretme

```bash
flutter analyze && flutter test
flutter test test/journal_recovery_test.dart          # A.3
tool/crash/run_kill_loop.sh 20 kill.txt               # gerçek SIGKILL
BENCH_VARIANT=sqlite BENCH_SIZES=10000 BENCH_OUT=o.json \
  flutter test tool/benchmarks/phase4_storage_compare_test.dart   # indeksli dal
BENCH_SIZES=10000 BENCH_OUT=o.json \
  flutter test tool/benchmarks/phase4_fts5_eval_test.dart          # indeksli dal
flutter test tool/benchmarks/phase4_hive_growth_bench_test.dart
```
