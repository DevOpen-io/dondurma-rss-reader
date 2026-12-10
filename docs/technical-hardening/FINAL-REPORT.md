# Final rapor — teknik sağlamlaştırma

[Teknik sağlamlaştırma dizini](README.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

## 1. Özet

`main` @ `36636e6` (1.8.0+23) üzerinde, yerel `feat/technical-hardening` branch'inde 18 commit. Önce baseline alındı; bulunan sorunların çoğu önce kırmızı bir testle yeniden üretildi, sonra düzeltildi. Düzeltilenler:

- extraction deferred yarışı,
- restore'da yer imi kaybı ve sessiz hata,
- regex ReDoS'un üstel sınıfı,
- sınırsız Google News okuması,
- karesel paylaşılan-link temizliği,
- cleanup sweep'in kayıt başına dosya taraması (1.000 kayıtta 3.481 ms → 38,4 ms),
- reset sırasında takılan yükleniyor durumu.

Android release lint çökmesinin kök nedeni bulundu ve AGP 9.3.2 ile hedeflendi; CI doğrulaması push gerektiriyor. 22 boşa geçen masaüstü testi gerçek koşuma alındı. Test paketi 1.117 geçen / 0 başarısız / 10 gerekçeli atlanan; kapsam %75,42 → %76,85; analyze 0 issue; kritik dosyalarda 20 tekrarda flaky yok.

## 2. Başlangıç durumu

[BASELINE.md](BASELINE.md): Flutter 3.50.2 / Dart 3.14.2. Testler 1.104/1.104 geçiyordu, analyze 0 issue, format kapısı 36 dosyada başarısızdı (önceden var), kapsam %75,42. CI'da imzalı APK lint'te düşüyordu, store preflight secret eksikliğinden duruyordu, macOS işine runner atanmamıştı.

## 3. İncelenen kapsam

`lib/` (135→136 dosya), `test/`, `native/lifecycle`, `hook/`, `packages/flutter_tts`, `android/` Gradle yapılandırması, masaüstü runner'ları, `.github/workflows/`, `docs/`. Üç salt-okunur alt denetim yapıldı (güvenlik; storage/backup/sync; lifecycle/platform). Ham notlar [appendix/](appendix/) altında; FINDINGS'e yalnız doğrulama durumu belirtilerek girdi.

## 4–6. Problemler, kök nedenler, çözülenler

Tam tablo [FINDINGS.md](FINDINGS.md):

- 12 düzeltildi ya da kısmen düzeltildi (TH-001…TH-012).
- 19 ertelendi (TH-020…TH-038).
- 5 ortam/süreç bulgusu (TH-040…TH-044).

## 7–8. Mimari değişiklikler ve FeedProvider

[ARCHITECTURE-AUDIT.md](ARCHITECTURE-AUDIT.md). Provider/ChangeNotifier korundu. FeedProvider 2.179 → 2.143 satır; işlem başına bildirim zaten 1 olduğu için rebuild optimizasyonu yapılmadı (kanıtsız olurdu). Ayrıştırma `FeedFetchMetadata` ile sınırlı tutuldu. Refresh/reset çitlerinin taşınması, önce o çitleri doğrudan sınayan testler gerektirdiği için yapılmadı. **FeedProvider refactor'ı kısmi.**

## 9–10. Storage ve benchmark

[STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md):

- Her mutasyon tüm JSON'u yeniden yazıyor; maliyet dosya boyutuyla doğrusal: 1k kayıt 17,8 ms, 5k 76 ms, 25k 433 ms.
- `mutateMany` eklendi ve sweep'te kullanıldı (%98,9).
- Gerçek ölçekte DB göçü gerekmiyor. Önerilen sonraki adım: gövdeleri ana JSON'dan ayırmak.
- SQLite/Drift/FTS5 karşılaştırması belgede; prototip yazılmadı.

## 11. RSS motoru

Yeniden yazılmadı. Host anahtarı karakterize edildi (`www.` birleştirmesi korundu, TH-035). Google News yolu sınırlandı. Parse throughput değişmedi (500 öğe: 1.906 → 1.892 öğe/s, gürültü bandında). Yerel HTTP ile 10–1.000 feed'lik refresh benchmark'ı yazılmadı; format matrisi için mevcut test kapsamına güvenildi, yeni format testi eklenmedi.

## 12. Extraction race

`extract()` → çağrıya ait `FullTextResult`; global marker kaldırıldı; `extractFullText()` API'si aynı (TH-001).

## 13. Lifecycle ve eşzamanlılık

TH-010 düzeltildi. Açık kalan riskler (gate açılış hatası, kısmi reset, ikinci masaüstü örneği, test edilmemiş matris hücreleri) [REMAINING-RISKS.md](REMAINING-RISKS.md) içinde. Gerçek süreç öldürme ve disk dolu testleri yapılmadı.

## 14. Backup/restore

TH-003/004/005 düzeltildi. Restore hâlâ tek transaction değil. Tam çevrimdışı arşiv için tasarım hazır, uygulanmadı ([SYNC-READINESS.md](SYNC-READINESS.md)).

## 15. Sync önerisi

Önce yerel hazırlık: kurulum kimliği, `updatedAt` ve silme kayıtları. Sonra v2 yedek formatı, ardından kullanıcı kontrollü WebDAV. Zorunlu hesap ya da backend eklenmedi.

## 16. Platform

[PLATFORM-MATRIX.md](PLATFORM-MATRIX.md):

- Android release APK/AAB ve Linux release yerelde derlendi.
- iOS, macOS ve Windows bu branch için derlenmedi.
- Hiçbir platformda runtime doğrulaması yapılmadı.

## 17. Android release build

AGP 9.3.1'in gömülü intellij-core'u JDK 17'de bulunmayan `List.removeLast()`'i çağırıyor; CI günlüğü eksik metodu açıkça adlandırıyor. AGP 9.3.2 notları bunu Issue #522845800 olarak düzeltilmiş listeliyor. Lint açık kaldı. Yerel derleme geçti; CI (JDK 17) doğrulaması bekliyor ([CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md)).

## 18. CI/CD

Store preflight için 7 secret eksik: BLOCKED, giderme adımları belgelendi. macOS iptali altyapı kaynaklı. Workflow'lar değiştirilmedi.

## 19. Güvenlik

[SECURITY-AUDIT.md](SECURITY-AUDIT.md): 3 MEDIUM bulgunun 2'si tamamen, 1'i kısmen düzeltildi; 1 LOW düzeltildi. Kalanlar LOW ya da INFORMATIONAL.

## 20–21. Performans, RAM ve CPU

[PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md):

- Sweep %94,5–99,8 iyileşti.
- Değişmeyen yollarda ±%7–19 ölçüm gürültüsü görüldü; A/B dönüşümlü koşuyla doğrulandı. Sıcak okumada tekrarlayan küçük fark not edildi (kod yolu aynı).
- Uygulama düzeyinde RAM, CPU, açılış ve kare süreleri **ölçülmedi**.

## 22. Kod metrikleri

`lib/` 135 → 136 dosya. `feed_provider.dart` 2.179 → 2.143 satır. Toplam diff 35 dosya, +1.664/−399 (dokümanlar hariç). Yeni bağımlılık yok.

## 23. Testler

[TEST-REPORT.md](TEST-REPORT.md): 1.127 test (1.117 geçti, 0 başarısız, 10 atlandı), kapsam %76,85, 20 tekrarda flaky yok (son iki düzeltmenin dokunduğu dosyalar ayrıca 20 kez koşuldu).

## 24–25. Değiştirilen ve yeni dosyalar

**Yeni:** `lib/services/feed_fetch_metadata.dart`; testler `extraction_race`, `feed_fetch_metadata`, `host_key`, `refresh_reset_pending`; `tool/benchmarks/{core_bench_test.dart,run.sh}`; `docs/technical-hardening/**`.

**Değişen:** `android/settings.gradle.kts`, `lib/providers/{bookmark,feed}_provider.dart`, `lib/services/{app_backup,article_cleanup_service,article_preparation_service,article_record_store,background_fetch_service,feed_list_filter,full_text_extraction_service,shared_links}.dart`, 17 test dosyası, `docs/development/architecture.md`, `docs/product/roadmap.md`, `docs/README.md`.

## 26. Commitler

`f26d86e`, `511f9a6`, `20d7a7b`, `2a0469d`, `e2e86f9`, `7c3e28a`, `a60565c`, `1817ad8`, `7976144`, `b4627ed`, `2aea22b`, `a535a21`, `a701e04`, `5018d40`, `56e5534` (dokümanlar), `4bf9679`, `1561e1b` ve son doküman düzeltmesi. `4bf9679` ve `1561e1b` bu çalışmanın kendi regresyonlarını (`1817ad8`, `7c3e28a`) düzeltir; ikisi de review'da yakalandı. Ayrıntı [IMPLEMENTATION.md](IMPLEMENTATION.md).

## 27. Çözülmeyenler

TH-020…TH-038 (öncelik sırası [REMAINING-RISKS.md](REMAINING-RISKS.md)).

## 28. Manuel test gerektirenler

- Push sonrası CI: `apk` (JDK 17 lint), macOS, Windows.
- Masaüstünde atlanan 2 testin davranışı: drawer'a düşme, Focus Read Mode.
- Masaüstü kısayolları ve pencere geri yükleme.
- İkinci örnek açma.
- Android cihazda restore senaryoları: aynı GUID'li iki feed ve hata durumu.
- Factory reset sırasında refresh.
- Uzun regex kurallarıyla liste performansı.

## 29. Önerilen sonraki işler

1. CI doğrulaması.
2. Lifecycle gate ve reset hata yolları.
3. Tek-örnek masaüstü.
4. Regex eşleştirmesini zaman bütçeli bir isolate'e taşıma.
5. Gövdeleri ana JSON'dan ayırma.
6. Transaction'lı restore ve boyut sınırı.
7. Atlanan masaüstü testlerinin harness'i.
8. Sync hazırlığı (kimlik, zaman damgası, silme kaydı).

## 30. Karar

**Hardening: `PARTIALLY COMPLETE`.** Doğrulanmış ve bağımsız düzeltmeler tamamlandı ve testli. Ancak şunlar kapsam dışında kaldı ya da yapılmadı:

- FeedProvider ayrıştırması sınırlı kaldı.
- Refresh benchmark'ı (yerel HTTP, 10–1.000 feed) yazılmadı.
- Uygulama düzeyinde açılış, RAM ve kare ölçümleri yapılmadı.
- Gerçek süreç/disk hatası testleri yapılmadı.
- Birkaç MEDIUM lifecycle riski (TH-022/023/024) açık.

**Release readiness: NOT READY.**

- Android release düzeltmesi CI'da doğrulanmadı.
- Store secret'ları eksik.
- iOS, macOS ve Windows bu branch için derlenmedi.
- Hiçbir platformda runtime doğrulaması yapılmadı.
