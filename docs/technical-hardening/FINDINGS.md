# Bulgular

[Teknik sağlamlaştırma dizini](README.md)

Her satır kanıtlı bir bulgudur. **Doğrulama** sütunu nasıl doğrulandığını söyler: *yeniden üretildi* (eski kodda kırmızı test ya da çalıştırılmış repro), *okundu* (koddan izlendi, tetiklenmedi), *PLAUSIBLE* (makul ama kanıtlanmadı). Ham denetim notları [appendix/](appendix/) altındadır.

Önem derecesi: CRITICAL / HIGH / MEDIUM / LOW / INFORMATIONAL. Durum: FIXED / PARTIALLY FIXED / NOT REPRODUCED / BLOCKED / DEFERRED / NOT APPLICABLE.

## Düzeltilenler

| ID | Problem | Severity | Root Cause | Status | Regression Test | Commit |
|---|---|---|---|---|---|---|
| TH-001 | Aynı URL'ye eşzamanlı full-text çağrılarında, gerçekten istek atıp 429 alan çağrı "deferred" sayılıyordu: deneme sayılmıyor, retry planlanmıyordu (tersi de mümkündü). | MEDIUM | `FullTextExtractionService._deferredUrls` URL anahtarlı, tüm çağıranların paylaştığı global marker; hazırlık hattı sonucu bir `await` sonra bu marker'dan okuyordu. | FIXED | `test/extraction_race_test.dart` (eski kodda `pending ≠ failed` ile kırmızı; 2 ve 10 eşzamanlı çağrı) | `f26d86e` |
| TH-002 | İmzalı GitHub APK işi CI'da `lintVitalAnalyzeRelease` içinde `NoSuchMethodError: JavaDocParser.parseDataItem` ile düşüyordu. | HIGH | AGP 9.3.0/9.3.1'in gömülü intellij-core'u JDK 21 API'si `List.removeLast()` çağırıyor; CI lint'i Temurin 17'de koşuyor. CI günlüğünde eksik metod açıkça `java.util.List.removeLast()`; AGP 9.3.2 notları bunu Issue #522845800 olarak düzeltilmiş listeliyor. Yerelde JDK 25 olduğu için yeniden üretilemedi. | PARTIALLY FIXED — yerel release APK/AAB/debug derlemesi geçti; JDK 17 yolu ancak CI'da doğrulanabilir (push bekliyor). Lint kapatılmadı. | — (build doğrulaması: [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md)) | `2a0469d` |
| TH-003 | Yedekten geri yüklemede aynı makale ID'sine sahip iki farklı feed'in yer iminden yalnız ilki geri geliyordu (veri kaybı). | HIGH | `restoreBookmarks` ilk kopyayı `_bookmarkedItemIds`'e ekliyor, kaynak indeksi (`_snapshotFeedsById`) döngü sonunda güncelleniyordu; ikinci feed'in kopyası "zaten kayıtlı" görünüyordu. `ArticleRef` kimliği kaynak başınadır. | FIXED | `app_backup_test.dart`: *one article id in two feeds restores both bookmarks* (eski kodda 1 ≠ 2) | `7c3e28a` |
| TH-004 | Yer imi yazımı başarısız olunca restore yine "başarılı" dönüyor, hata işlenmemiş async hata olarak kayboluyordu. | MEDIUM | `restoreBookmarks` `_saveBookmarkStates()`'i beklemiyordu. | FIXED | *a failed bookmark write fails the restore before settings change* (eski kodda kırmızı) | `7c3e28a` |
| TH-005 | Restore ayarları ilk uyguluyordu; sonraki bir adım başarısız olursa yedeğin ayarları yarım veriyle kalıyordu. `architecture.md` ayarların en son değiştiğini söylüyordu. | MEDIUM | Uygulama sırası dokümanla çelişiyordu. | PARTIALLY FIXED — ayarlar artık en son; geri yüklenen yer imlerinin kalıcı kaydı ayarlar uygulandıktan sonra başlıyor (tam metin seçimi geri yüklenen `autoFullText`'i izler); restore hâlâ tek bir transaction değil. | aynı test + *restored bookmarks follow the restored full-text setting* | `7c3e28a`, `1561e1b` |
| TH-006 | Regex keyword kuralları UI isolate'ini saniyelerce dondurabiliyordu; kaydedilmiş ya da yedekten gelen kural her açılışta tekrarlıyordu. | MEDIUM | Guard yalnız düz `(a+)+` biçimini tanıyordu; `((a+))+`, `(?:(a+))+`, `(a\|aa)+`, `(\w\|\d)+` geçiyordu (~25 karakterlik başlıkta 4,9 s). | PARTIALLY FIXED — üstel geri izleme yapan tüm tekrarlanan-grup biçimleri artık reddediliyor; polinom durumlar (`a*a*x`: 1000 karakterde 1,4 s; `\w*\w*\w*x`: 34 s) açık. | `keyword_rules_test.dart`: *repeated groups that backtrack exponentially are refused* (`(a+){12}$`, `(a\|aa){20}$` dahil) | `1817ad8`, `4bf9679` |
| TH-007 | Google News yönlendirme cevabı (batchexecute POST) sınırsız okunuyordu; herhangi bir host `/articles/` stub'ı ile belleğe sınırsız veri akıtabiliyordu (otomatik çevrimdışı hazırlıkta tıklama gerekmeden). | MEDIUM | `client.post(...).body` — diğer tüm yanıtlar `sendBounded` ile sınırlıyken bu yol değildi. | FIXED — 256 KiB sınır. | `full_text_extraction_test.dart`: *an oversized redirect answer is dropped mid-stream* (eski kodda 64 MiB okunuyordu) | `a60565c` |
| TH-008 | Başka bir uygulamadan paylaşılan linkin sonundaki işaretlerin temizlenmesi karesel; 40.000 `)` UI'yi ~6,7 s donduruyordu (paylaşım activity'si export edilmiş). | LOW | Her silinen karakter için tüm parantezler yeniden sayılıyordu. | FIXED | `shared_links_test.dart`: *trailing punctuation is trimmed in linear time* | `7976144` |
| TH-009 | Cleanup sweep, değişiklik olmasa da her kayıt için ayrı kilit + tüm state dosyasını okuma yapıyordu; her cache kaydından sonra 1.000 kayıtta ~3,5 s. | MEDIUM | Kayıt başına `mutate`; toplu mutasyon API'si yoktu. | FIXED — `ArticleRecordStore.mutateMany`: tek kilit, tek okuma, en fazla tek yazım; kilit içi yeniden doğrulama korunuyor. 3.481 ms → 38,4 ms (A/B tekrarı: 3.683–4.184 ms → 37,1–37,8 ms). | `s2_storage_foundation_test.dart` (3 yeni test); `s5` yarış testi yeni yolu da sınıyor | `b4627ed` |
| TH-010 | Lifecycle gate bir refresh'i reddedince (reset aşamalar arasında) liste oturum boyunca "yükleniyor" durumunda kalıyordu. | MEDIUM | `_performRefresh` `isLoading=true` yapıp bildirdikten sonra `beginWork()`'ü bekliyordu; `LifecycleResetPending` atınca kimse `isLoading`'i sıfırlamıyordu. | FIXED | `refresh_reset_pending_test.dart` (eski kodda kırmızı) | `2aea22b` |
| TH-011 | HTTP fetch metadata (`feedValidators`, `feedRedirects`) çözümleme kodu ön plan ve arka plan isolate'inde ayrı kopyalar halindeydi. | LOW | Tekrarlanan kod; bozuk değer işleme davranışı ayrışabilirdi. | FIXED — `FeedFetchMetadata`, depolama formatı aynı. | `feed_fetch_metadata_test.dart` | `20d7a7b` |
| TH-012 | 22 masaüstü widget testi hiçbir şey sınamadan geçiyordu. | MEDIUM (test güvenilirliği) | `if (!PlatformCaps.isDesktop) return;` + testlerde `defaultTargetPlatform` android. | PARTIALLY FIXED — 22'si de linux varyantıyla koşuyor: 12 gerçekten geçiyor, 10'u gerekçeli `skip` (8 harness asılı kalıyor, 2 linux'ta başarısız). Ayrıntı [TEST-REPORT.md](TEST-REPORT.md). | 22 testin kendisi | `a535a21`, `5018d40` |

## Ertelenen / açık olanlar

| ID | Problem | Severity | Doğrulama | Status | Not |
|---|---|---|---|---|---|
| TH-020 | Her `ArticleRecordStore` mutasyonu tüm JSON state'i (tüm gövdeler dahil) UI isolate'inde encode edip yeniden yazıyor: 1k kayıt/2,6 MB → 17,8 ms, 5k/12,9 MB → 76 ms, 25k/64,7 MB → 433 ms (baseline.json medyanları). | MEDIUM | ölçüldü | DEFERRED | Mimari değişiklik; seçenekler [STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md). Gerçek ölçek: temp cache ≤300 kayıt, yer imleri tipik yüzler. |
| TH-021 | Polinom regex maliyeti (TH-006'nın kalanı). | MEDIUM | yeniden üretildi | DEFERRED | Kesin çözüm eşleştirmeyi zaman bütçeli bir isolate'e taşımak. |
| TH-022 | `AppLifecycleGate` açılış hatalarını (10 s mutex zaman aşımı, bozuk journal) yutuyor; uygulama tüm ömrü boyunca gate'siz çalışabiliyor. | MEDIUM | okundu; tetikleyici PLAUSIBLE | DEFERRED | Kullanıcıya görünür bir durum + yeniden deneme gerekir; tasarım kararı. |
| TH-023 | `beginReset` zaman aşımı/journal hatasında `AppResetService.run` false dönüyor ama ayarlar ekranı yer imlerini ve ayarları yine siliyor; abonelikler, cache, kayıtlar kalıyor. | MEDIUM | okundu | DEFERRED | Kısmi silme; düzeltmesi UI akışı değişikliği gerektirir. |
| TH-024 | İkinci masaüstü örneği: Linux `G_APPLICATION_NON_UNIQUE`, Windows'ta instance mutex yok; tek koruma hive_ce kilidi (iki Dart süreciyle `errno 11` yeniden üretildi), ikinci örnek `runApp` öncesi düşüyor ve görünmez kalabilir. | MEDIUM | kilit davranışı yeniden üretildi; görünmez pencere PLAUSIBLE | DEFERRED | Tek-örnek devri (tray ve kapanış sonrası arka plan için de ön koşul). |
| TH-025 | UI depolama sahipliğini son Hive yazımından önce bırakıyor (`main.dart` kapanış sırası). | LOW | okundu | DEFERRED | |
| TH-026 | Arka plan görevi ile UI'nin aynı anda Hive yazma penceresi (sahiplik devri yarışı). | LOW | PLAUSIBLE | DEFERRED | |
| TH-027 | Factory reset görsel/thumbnail cache'lerini temizlemiyor; `deleteAllManaged` hataları yok sayılıyor. | LOW (gizlilik) | okundu | DEFERRED | |
| TH-028 | Sidecar kilit 2 dk duvar saati yaşına göre çalınabiliyor; ileri saat atlaması canlı kilidi çaldırabilir. | LOW | PLAUSIBLE | DEFERRED | |
| TH-029 | Abonelik ekleme yolunda `await claimFeedBatch` sonrası reset nesli yeniden kontrol edilmiyor. | LOW | okundu | DEFERRED | |
| TH-030 | 10.000 okundu işareti geri yüklenince bir sonraki işaretlemede sınır budaması canlı olmayan işaretleri siliyor (10000 → 0). | LOW | yeniden üretildi | DEFERRED | Tasarlanmış üst sınır davranışı; restore'un sınırın altında kalması dokümante. |
| TH-031 | Yedek dosyasında boyut sınırı yok, UI isolate'inde iki kez `jsonDecode`. | LOW | okundu; donma etkisi PLAUSIBLE | DEFERRED | |
| TH-032 | Klasör ikonu değerleri `toString()` ile saklanıyor (`{"evil":1}` → `"{evil: 1}"`); `version` ≤ 0 kabul ediliyor. | LOW | yeniden üretildi | DEFERRED | Zararsız ama doğrulama gevşek. |
| TH-033 | Kimlik bilgisi/token içerebilen feed URL'leri release'te `debugPrint` ile loglanıyor. | LOW | okundu | DEFERRED | |
| TH-034 | Uygulama içi tarayıcının "harici aç" düğmesi şema kontrolü yapmıyor (yalnız ad-block kapalıyken). | LOW | PLAUSIBLE (sayfanın şemayı değiştirip değiştiremeyeceği sınanmadı) | DEFERRED | |
| TH-035 | `www.` normalizasyonu tüm alan adlarında birleştiriyor (roadmap #1). | LOW | okundu | DEFERRED — davranışı sabitleyen testler eklendi (`511f9a6`). Birleştirmenin bedeli en fazla bir pacing aralığı; ayırmak aynı rate limiter'a patlama riskini artırır. Kullanıcı kararı. |
| TH-036 | Masaüstü kısayolları açılışta odak olmadan çalışmayabilir; pencere kaydı çıkışta flush edilmiyor, maksimize boyut kaydediliyor. | LOW | PLAUSIBLE | DEFERRED | Gerçek masaüstü çalıştırması yapılmadı. |
| TH-037 | Android cleartext / iOS ATS istisnası yok; uygulama içi WebView düz http LAN sayfalarını muhtemelen reddeder (feed çekimi çalışır). | INFORMATIONAL | PLAUSIBLE | DEFERRED | Cihazda sınanmadı. |
| TH-038 | OPML import şema kontrolü yapmıyor; önerilen-feed indirmesinde boyut/zaman sınırı yok; `allowBackup` varsayılan, Hive şifresiz. | INFORMATIONAL | okundu | DEFERRED | |

## Ortam / süreç bulguları

| ID | Problem | Severity | Status | Not |
|---|---|---|---|---|
| TH-040 | `dart format --set-exit-if-changed lib test` başlangıçta 36 dosyada başarısız. | LOW | DEFERRED (önceden var) | Yeni dosyalar formatlı; toplu yeniden formatlama ilgisiz diff üretir. |
| TH-041 | Store preflight: 7 secret eksik (`PLAY_SERVICE_ACCOUNT_JSON`, `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROFILE_BASE64`, `ASC_KEY_BASE64`, `ASC_KEY_ID`, `ASC_ISSUER_ID`). | HIGH (yayın için) | BLOCKED | Fail-closed davranış doğru; giderme adımları [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md). |
| TH-042 | macOS CI işi iptal. | INFORMATIONAL | NOT APPLICABLE (altyapı) | Runner hiç atanmadı ("not acquired by Runner … capacity"); kod hatası yok. |
| TH-043 | Yerel Flutter 3.47.8 idi (CI 3.50.2); `pub get --enforce-lockfile` ve analiz başarısızdı. | INFORMATIONAL | FIXED (kullanıcı SDK'yı güncelledi) | |
| TH-044 | Ana çalışma ağacında commit edilmemiş toplu `pubspec.lock` yükseltmesi belirdi (SDK güncellemesiyle). | INFORMATIONAL | NOT APPLICABLE | Bu çalışmaya dahil edilmedi; diff ayrı saklandı, dosya HEAD'e döndürüldü. |
