# Mimari denetim

[Teknik sağlamlaştırma dizini](README.md) · [Mimari rehber](../development/architecture.md) · [Çevrimdışı depolama](../development/offline-storage.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

Bu sayfa mevcut mimari rehberleri tekrar etmez; kaynak kodla karşılaştırmanın sonucunu ve FeedProvider değerlendirmesini kaydeder.

## Harita (kaynak koddan)

- **Provider'lar:** `SettingsProvider`, `SubscriptionProvider`, `BookmarkProvider` → `ChangeNotifierProxyProvider3` ile `FeedProvider` (her proxy güncellemesinde `update()` → `_manageCacheTimer()`); sayfa başına `ArticlePageProvider`.
- **HTTP yaşam döngüsü:** `FeedRefresher` (en çok 5 eşzamanlı, `AsyncSemaphore`) → `HostPacer` (host başına aralık, isolate içi) → `FeedBackoff` (host + feed cooldown, `Retry-After`; isolate başına slot, birleştirerek okunur) → `FeedService` (manuel yönlendirme, `sendBounded` 8 MiB, ETag/Last-Modified, 304) → `compute(parseFeedBody)`.
- **Parse:** RSS 2.0, RSS 1.0/RDF, Atom, JSON Feed; karakter kodu bildirilen charset'ten; öğeler feed başına 50 ile sınırlı (`capItems`).
- **Ön/arka plan:** Workmanager görevi kendi isolate'inde; UI yaşarken Hive'a yazmaz, `StorageOwner` ile devreder. Ortak durum Hive `feeds` anahtarları + `ArticleRecordStore` dosyası + sidecar kilitler.
- **Makale kimliği:** `ArticleRef(feedUrl, normalizeId)`; okundu durumu kaynak başına (`ReadState`).
- **Çevrimdışı depolama:** `ArticleRecordStore` (tek JSON, generation/tombstone, persisted epoch), `ArticleMediaStore` (içerik adresli `m_<hex>` dosyalar), `TempCacheMembership` (≤ `offlineCacheLimit`), `ArticlePreparationService` (tam metin + medya, `HostPacer`/`FeedBackoff` ile), `ArticleCleanupService` (sweep).
- **Lifecycle:** `LifecycleGate` (ticket, epoch, journaled reset), native `lifecycle_mutex` (FFI, `hook/build.dart` ile C derlemesi), `AppResetService` aşamalı factory reset.
- **Release:** `build-and-release.yml` (checks, ci-apk, tag'de preflight → store build/submit), `github-apk-release.yml` (imzalı APK + Linux/Windows/macOS paketleri), `desktop-build.yml`.

## Doküman ↔ kod çelişkileri

| Doküman | Kod (başlangıç) | Sonuç |
|---|---|---|
| `architecture.md`: restore ayarları en son değiştirir | `restoreAppBackup` ayarları ilk uyguluyordu | Kod dokümana uyduruldu (TH-005) |
| `offline-storage.md`: kimlik kaynak başına | `restoreBookmarks` aynı ID'li ikinci kaynağı düşürüyordu | Kod düzeltildi (TH-003) |
| `architecture.md`: iç içe tekrar içeren desenler reddedilir | Guard yalnız düz biçimi yakalıyordu | Kod düzeltildi, doküman netleştirildi (TH-006) |
| `docs/product/roadmap.md` #2: deferred marker yarışı | Doğrulandı | Çözüldü, roadmap güncellendi (TH-001) |

## FeedProvider değerlendirmesi

Başlangıçta 2.179 satır, 27 `notifyListeners()` çağrı noktası, 37 import. Sorumlulukların önemli kısmı zaten ayrı saf servislerde: `feed_refresh` (geçiş orkestrasyonu), `feed_cache_policy`, `feed_list_filter`, `feed_decisions`, `feed_schedule`, `feed_backoff`, `feed_date_groups`, `read_state`. Provider'da kalanlar büyük ölçüde bunları birbirine bağlayan durum ve lifecycle çitleri (`_resetGeneration`, `_cacheGeneration`, ticket'lar, birleştirilmiş refresh döngüsü).

**Ölçüm:** okundu işaretleme, toplu okundu işaretleme ve arama başına tam **1** `notifyListeners` (benchmark `provider.notify_counts`); 5.000 öğede okundu işaretleme + filtre yeniden hesaplama medyanı 0,69 ms → 0,81 ms, arama + filtre 2,52 → 2,57 ms (baseline → final; değişmeyen kod, gürültü bandında). Bildirim sıklığında ya da filtrelemede ölçülebilir bir darboğaz bulunmadı; bu yüzden selector/granüler bildirim değişikliği yapılmadı (rebuild azaltımı kanıtsız olurdu).

**Yapılan ayrıştırma:** HTTP fetch metadata kalıcılığı (`FeedFetchMetadata`, TH-011) — ön ve arka plan isolate'inin ayrı kopyalarını birleştirdi; depolama formatı değişmedi.

**Bilerek ayrıştırılmayanlar:** refresh döngüsü, reset/generation çitleri ve cache kaydetme zinciri. Bu kodlar birbirinin `await` noktalarına bağlı çitlerle korunuyor; davranış değişikliği olmadan taşımak için önce bu çitleri doğrudan sınayan testler gerekir (lifecycle denetimi bu alanda test boşlukları buldu, bkz. [REMAINING-RISKS.md](REMAINING-RISKS.md)). Satır sayısını düşürmek tek başına hedef değil.

| Metrik | Önce | Sonra | Fark |
|---|---:|---:|---:|
| `feed_provider.dart` satır | 2.179 | 2.143 | −36 |
| `notifyListeners()` çağrı noktası | 27 | 27 | 0 |
| İşlem başına bildirim (okundu/arama) | 1 | 1 | 0 |
| `FeedProvider` import | 37 | 38 | +1 (`feed_fetch_metadata`) |
| Public API kırılması | — | 0 | `FeedProvider`'ın public API'si değişmedi |

Diğer public API değişiklikleri (uygulama içi, kütüphane değil): `FullTextExtractionService.wasDeferred`/`debugMarkDeferred` kaldırıldı, `extract()` + `FullTextResult` eklendi (`extractFullText` aynı); `ArticlePreparationService(extractFullText:)` parametresi `Future<FullTextResult>` döndürür; `BookmarkProvider.restoreBookmarks` `Future<int>` döndürür; `ArticleRecordStore.mutateMany` eklendi.

Provider/ChangeNotifier mimarisi korundu; başka bir state management kütüphanesine geçilmedi.
