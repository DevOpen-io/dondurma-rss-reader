# Test raporu

[Teknik sağlamlaştırma dizini](README.md)

## Sayılar

| Metrik | Baseline (`36636e6`) | Final (`feat/technical-hardening`) | Fark |
|---|---:|---:|---:|
| Test dosyası (`*_test.dart`) | 103 | 107 | +4 |
| Toplam test | 1.104 | 1.126 | +22 |
| Başarılı | 1.104 | 1.116 | +12 |
| Başarısız | 0 | 0 | 0 |
| Atlanan (skipped) | 0 | 10 | +10 (aşağıda) |
| Satır kapsamı | %75,42 (10.982 / 14.561) | %76,84 (11.233 / 14.618) | +1,42 puan |
| `flutter analyze` | 0 issue | 0 issue | 0 |
| `dart format` (lib + test) | 36 dosya formatsız | 36 dosya formatsız (aynı liste) | 0 |

Komutlar: `flutter test --coverage --reporter json`, `flutter analyze`, `dart format --output=none --set-exit-if-changed lib test`. Süre: baseline 53,5 s (yeni worktree'de ilk derleme dahil), final 32,6 s; ilk derleme farkı nedeniyle karşılaştırılabilir değil.

**Başarılı sayısı neden yalnız +12:** baseline'daki 1.104 başarının 22'si hiçbir şey sınamadan dönen masaüstü testleriydi (TH-012). Final'de bu 22 testin 12'si linux'ta gerçekten geçiyor, 10'u açıkça atlanıyor. Yeni eklenen 22 test de geçiyor.

## Eklenen regresyon testleri

| Test | Bulgu | Eski kodda |
|---|---|---|
| `extraction_race_test.dart` — fetched 429 counted as attempt | TH-001 | kırmızı (`pending ≠ failed`) |
| `extraction_race_test.dart` — 10 concurrent calls / forced retry | TH-001 | API yoktu |
| `app_backup_test.dart` — one article id in two feeds | TH-003 | kırmızı (1 ≠ 2) |
| `app_backup_test.dart` — failed bookmark write fails restore before settings | TH-004/005 | kırmızı (hata yutuluyordu) |
| `full_text_extraction_test.dart` — oversized redirect answer | TH-007 | kırmızı (64 MiB okundu) |
| `keyword_rules_test.dart` — repeated groups refused | TH-006 | kırmızı |
| `shared_links_test.dart` — linear trimming | TH-008 | kırmızı (6,7 s) |
| `s2_storage_foundation_test.dart` — `mutateMany` ×3 | TH-009 | API yoktu |
| `refresh_reset_pending_test.dart` | TH-010 | kırmızı (`isLoading` true) |
| `feed_fetch_metadata_test.dart` ×3 | TH-011 | API yoktu |
| `host_key_test.dart` ×7 | TH-035 | karakterizasyon (yeşil) |

Mevcut testlerde yapılan değişiklikler: extract seam'i `FullTextResult` döndürecek şekilde mekanik güncellendi (assertion'lar aynı); s3'teki deferred testi `debugMarkDeferred` yerine `FullTextResult.deferred()` ile aynı senaryoyu kuruyor; s5 yarış testinin kancası `mutateMany` için de tetikleniyor. Hiçbir assertion gevşetilmedi, hiçbir test silinmedi.

## Atlanan 10 test (TH-012)

Hepsi daha önce `if (!PlatformCaps.isDesktop) return;` yüzünden hiç koşmamıştı; artık linux varyantıyla koşturuluyor, aşağıdakiler gerekçeli `skip: true`:

| Dosya | Test | Neden |
|---|---|---|
| `desktop_nav_selection_test.dart` | 7 sidebar testi (`seed()` kullanan) + *a category literally named All News* | Kurulum sahte zaman diliminde gerçek Hive G/Ç'sini bekliyor ve asılı kalıyor. `addFeedsBatch`'i `tester.runAsync` içine almak tek başına yetmedi (sonraki refresh/`pumpAndSettle` beklemesi de incelenmeli). |
| `desktop_nav_selection_test.dart` | *Focus Read Mode toggles and Escape exits it* | linux'ta başarısız |
| `desktop_layout_test.dart` | *explorer demotes to a drawer below the pin breakpoint* | linux'ta başarısız: pin eşiğinin altında `DesktopSidebar` hâlâ bulunuyor |

Son ikisinin gerçek ürün hatası mı yoksa eskimiş test mi olduğu masaüstünde çalıştırılmadan belirlenemedi; ürün kodu değiştirilmedi.

## Flaky kontrolü

Kritik eşzamanlılık/lifecycle/kalıcılık/refresh dosyaları **20 kez** art arda koşuldu (`s2_storage_foundation`, `s3_preparation_engine`, `s5_cleanup_lifecycle`, `app_backup`, `full_text_extraction`, `lifecycle_publication`, `app_reset_recovery`, `incremental_refresh_scheduler`, `keyword_rules`, `lifecycle_coordinator`; final'de ek olarak `extraction_race`, `refresh_reset_pending`):

| Taraf | Koşu | Test/koşu | Sonuç |
|---|---:|---:|---|
| Baseline | 20 | 205 | 20/20 tamamı geçti |
| Final | 20 | 216 | 20/20 tamamı geçti |

Flaky test bulunmadı. Yeni testler rastgele `sleep` kullanmıyor: sıralama `Completer`, yerel loopback HTTP sunucusu ve kilit kancalarıyla kuruluyor (`refresh_reset_pending` ve `shared_links` testlerindeki süre üst sınırları 1 s; ölçülen değerler milisaniye düzeyinde).

## Test edilmeyenler

Gerçek cihaz/emülatör, uygulama penceresi, gerçek süreç öldürme (kill) altında Hive yazımı, disk dolu / salt-okunur dosya sistemi, `_migrateHiveBoxes`, iki gerçek isolate'in aynı Hive kutusuna yazması, kullanıcı senaryolarının (onboarding, OPML, bildirimler, TTS, ikon/dil/tema değiştirme, yükseltme) uçtan uca manuel geçişi. Bu çalışma bunlar için yalnız mevcut otomatik testlere dayanıyor.
