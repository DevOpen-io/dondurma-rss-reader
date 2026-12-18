# Çevrimdışı Makale Saklama

Kaynak koduyla karşılaştırma: 2026-10-11.

[Belge dizini](../README.md) · [Mimari](architecture.md)

## Kalıcı verinin sınırları

Hive `settings`, `feeds` ve `bookmarks` kutuları tercihleri, abonelikleri, liste snapshot'larını ve yer imlerini saklar. Çevrimdışı okuma için ayrıca iki alan vardır:

| Bileşen | Sorumluluk |
| --- | --- |
| [ArticleRecordStore](../../lib/services/article_record_store.dart) | Gövde snapshot'ı, medya manifest'i, sahipler, retry bilgisi, generation ve tombstone |
| [ArticleMediaStore](../../lib/services/article_media_store.dart) | Uygulama documents dizininde URL'den türetilen dosya adıyla paylaşılan `offline_media` havuzu |

`ArticleRecordStore`, `feeds` kutusunun yanında bir snapshot JSON'u ve ona eklenen bir değişiklik günlüğü (append log) kullanır ([ADR-002](../technical-hardening/ADR-002-journaled-archive.md)). Yazımları kernel kilidi (`flock`/`LockFileEx`, `.flock` dosyası) seri hale getirir; sahibi ölünce kilidi kernel bırakır. Foreground ve Workmanager ayrı Hive bellek görünümlerine sahip olduğundan ortak kayıtların yazımını bu kilit korur. `ImageCacheService` ve thumbnail cache'leri bu kalıcı havuzdan ayrıdır; görsel cache'inin dolu olması makalenin çevrimdışı hazır olduğunu kanıtlamaz.

Bildirimlerin `ObservedArticleStore` geçmişi de ayrı state'tir. Cache temizleme veya makale sahipliği, bir öğenin bildirim açısından yeniden yeni sayılması için gerekçe değildir.

Başlangıçta eski Hive yer imleri kalıcı makale kayıtlarına uzlaştırılır; mevcut gövde ve medya korunur, eksik kayıtlar `bookmark` sahipliğiyle oluşturulur. Cache üyeliği/temizleme bu yerel uzlaştırmanın tamamlanmasını bekler. İşlem kendi başına indirme izni vermez; otomatik hazırlık yine unmetered bağlantı koşuluna tabidir. Başarısız taşımada Hive kopyası korunur ve sonraki başlangıçta yeniden denenir.

## Sahiplik ve geçici cache

Bir makale kaydı `bookmark`, `tempCache` veya her iki sahibini taşıyabilir. Yer imi kalıcı kullanıcı talebidir. Geçici cache üyeliğini [TempCacheMembership](../../lib/services/temp_cache_membership.dart) belirler:

- Aktif aboneliklerden gelen, kalıcı keyword filtrelerine uyan, yer imi olmayan adaylar alınır.
- URL/kimlik üzerinden tekilleştirilmiş global en yeni N öğe seçilir; feed başına kota yoktur.
- Tarihsiz makalelerin sırası kalıcı ilk gözlem zamanına dayanır.
- Hazır bir makale olmak daha yeni bir adayın önüne geçme hakkı vermez.
- Feed yanıtından kaybolan mevcut üye, aboneliği sürüyorsa aday kalır; yeni makaleler tarafından sınır dışına itilince veya aboneliği kaldırılınca üyeliği biter.
- Cache sınırından çıkan kayıttan yalnız `tempCache` sahibi kaldırılır; yer imi sahipliği korunur.

Görünüm filtreleri ve arama bu üyelik seçimini daraltmaz. `offlineCacheLimit` geçici koleksiyonun sınırıdır; yer imleri bu kotaya sayılmaz.

## Hazırlık hattı

[ArticlePreparationService](../../lib/services/article_preparation_service.dart) önce kalıcı kayıt ve pending manifest oluşturur, ardından metin/görselleri hazırlar. Feed'in `fullTextEnabled ?? autoFullText` tercihi kullanılır; çıkarım başarısız olsa bile mevcut RSS gövdesi korunur. RSS gövdesinden fazlasını vermeyen çıkarım da başarısızlıktır; `extracted` olarak kaydedilmez. Tam metin için tek offline kaynak budur: makale sayfası tam metni açarken önce kaydın `bodySource == 'extracted'` gövdesini ağsız kullanır (o da feed gövdesinden fazlasını vermiyorsa kullanmaz), yoksa çıkarımı dener. Eski ön plan ön yüklemesi (`prefetchedFullText`, ölçülü bağlantıda da indirip gövdeyi `cachedItemsJson` içine gömen yol) kaldırıldı; eski cache'lerdeki alan okunmaz ve sonraki kayıtta düşer.

Otomatik `preparePending` yalnız servisin unmetered kabul ettiği bağlantıda çalışır. Açık kullanıcı eylemiyle `prepareArticle` tek makale için bağlantı türünden bağımsız bir geçişe izin verir. Her parça bir geçişte en fazla bir kez denenir; hazır parçalar tekrar indirilmez. Paralel transfer sınırı servis instance'ı başınadır, isolate'ler arasında global bir indirme kotası değildir.

`pending`, `ready`, `failed`, `gone` durumları gövde/medya hazırlığını belirtir. Geçici hata retry planlar; kalıcı olarak kullanılamayan medya `gone` olur. Cooldown yüzünden hiç çıkılmayan istek pending kalır ve hata denemesi sayılmaz.

Hazırlık servisi `HostPacer` ve `FeedBackoff`'u kendi isolate'ındaki feed/extraction hattıyla paylaşır; hem uygulama kökü hem background akışı ortak instance'ları enjekte eder. Manuel retry yerel tahmini beklemeyi atlayabilir; sunucunun etkin `Retry-After` beklemesini atlayamaz. Ön plan ve arka plan cooldown snapshot'ları ayrı Hive anahtarlarına yazılır ve birlikte okunur; bu düzen anlık process-wide koordinasyon garantisi vermez.

## Temizleme ve reset

[ArticleCleanupService](../../lib/services/article_cleanup_service.dart) sahipsiz kaydı tombstone yapar, hiçbir canlı manifest'in kullanmadığı medya dosyalarını koruma süresinden sonra bırakır. Paylaşılan görseli başka bir makale kullanıyorsa dosya kalır. Kayıt verisi çözümlenemiyorsa dosyanın sahipsiz olduğu kanıtlanamaz; temizleme dosya silmeden durur.

Kayıtlar kaynak instance'ına göre (`ArticleRef`: abonelik URL'si + normalize ID, typed key) tutulur; aynı GUID'i taşıyan iki feed iki ayrı kayıttır.

Dosyalar ([ADR-002](../technical-hardening/ADR-002-journaled-archive.md)):

- `.article-archive.v3.json`: snapshot. İlk üyesi `gen` (generation), gövdesi schema 2 ile aynı.
- `.article-archive.v3.json.log`: append log. İlk kaydı `{"gen": G}` başlığı; yalnız aynı generation'daki snapshot'a uygulanır. Her kayıt (frame) uzunluk + FNV-1a-32 checksum + bir mutasyonun delta'sıdır; `mutateMany` tek frame'dir, hepsi ya da hiçbiri.
- `.article-archive.v3.json.flock`: kernel kilidi (yazarlar özel, okuyucular paylaşımlı alır). Silinmez, yeniden adlandırılmaz.
- `.article-archive.v3.json.flock.gate`: yazar önceliği kapısı. Bekleyen yazar bunu tutarken yeni okuyucu girmez. Silinmez.

Kurallar:

- Bir mutasyon yalnız kendi frame'ini ekler ve `flush` eder; snapshot'a dokunmaz. Var olan bir kayıtta frame yalnız değişen alanları taşır (`p` yaması), değişmeyen gövde yeniden yazılmaz. Okuyucular dosyaları paylaşımlı kilit altında okur, böylece yalnız commit'lenmiş (flush'ı başarılı) frame görürler; önbelleği olan okuyucu kilit meşgulse beklemez, son commit'li görüntüsünü döner. Görmedikleri log baytlarını işlerler; 64 KiB'tan uzun kuyruk yardımcı isolate'te tek delta'ya katlanır.
- Yazım sonucu: `applied` (flush'lı), `rejected`, `failed` (commit yok), `unknown` (flush ve geri alma başarısız; olası commit). Çağıranlar `unknown`'ı başarı saymaz. `TempCacheMembership.reconcile` `MembershipPass` döner; `FeedProvider.clearCache` kalıcı olarak temizleyemezse `false` döner.
- Son frame yarım ya da checksum'ı tutmuyorsa yarıda kalmış bir eklemedir: okuyucular yok sayar, sonraki yazar keser. Arkasından bayt gelen bozuk bir frame fail closed'dur (okuma `null`, yazım `failed`).
- Log snapshot boyutunu (en az 1 MiB) geçince compaction yeni generation'da önce snapshot'ı, sonra boş log'u yayımlar. Compaction ve migration önce boş alanı kontrol eder; başarısız compaction log 1 MiB büyüyene kadar yeniden denenmez. Ölü bir bakımın `*.tmp.*` dosyaları ilk kilitte silinir. Aradaki çökme eski generation'da bir log bırakır; snapshot onu zaten içerdiğinden yok sayılır. Yazar eklemeden önce snapshot'ın generation'ını kontrol eder.
- 256 KiB'tan büyük arşivlerin yüklenmesi ve compaction'ı yardımcı isolate'te yapılır.
- Web'de (Hive) log yoktur: her mutasyon tüm state'i yazar.

Migration: v3 yokken store kilidi altında önce schema-2 `.article-archive.v2.json`'dan (aynı biçim), o da yoksa schema-1 `.article-archive.json`'dan bir kez türetilir. Okunamayan bir girdi fail closed'dur, hiçbir şey yazılmaz. v2'den göç yardımcı isolate'te yapılır; v3 yayımlanıp dizin `fsync`'lendikten sonra v2 boş bir state'e yazılır. v1 dosyasına migration dokunmaz. Schema-1 kayıtlarından bilinen tek instance ile eşleşmeyen karantinaya alınır (byte ve manifest korunur, GC referansı sayılır, hiçbir instance'ın offline kopyası gösterilmez). Epoch taşınır; reset üç dosyayı da temizler.

Çok kaynaklı yayınlar ortak yaşam döngüsü kapısından geçer ([lifecycle_gate](../../lib/services/lifecycle_gate.dart), native [mutex](../../native/lifecycle/README.md)): iş başlarken ticket alınır; medya byte'ı + manifest, GC'nin son referans kararı + silme, observation claim'i ve background cache/validator yazıları o ticket ile kapı altında yayınlanır. Fabrika sıfırlaması journal'lı bir reset'tir ([AppResetService](../../lib/services/app_reset_service.dart)); yarıda kalırsa uygulama ve background girişleri depolamayı okumadan önce tamamlar. Kapı açılamazsa (kilit zaman aşımı, okunamayan journal, erişilemeyen dizin) izolat kapısız çalışmaz: `UnavailableLifecycleGate` her yayını ve reset'i `LifecycleUnavailable` ile kapalı-güvenli reddeder, gerçek kapıyı en çok 30 sn'de bir yeniden açmayı dener ve UI nedenini bir kez söyler. Reset `AppResetService.start` ile `completed` / `pending` / `notStarted` döner; sağlayıcıların bellek durumu yalnız reset niyeti kalıcı olduktan sonra (`onStarted`) bırakılır, başlayamayan reset hiçbir şey silmez.

Generation, tombstone ve persisted epoch kontrolleri eski async işlerin silinen kayıtları diriltmesini önler. `ArticlePreparationService.resetFence()` kuyruktaki eski mutasyonları sınırlar; `cacheEpoch` cache temizliğiyle yarışan background yazılarına karşı kullanılır. Fabrika sıfırlaması ve cache temizleme aynı yaşam döngüsü değildir: cache temizliği yer imlerini korur.

## UI durumu ve testler

[ArticleStatus](../../lib/services/article_status.dart) okunabilir gövdeyi, tamamlanmış medyayı, sahipliği ve bekleme nedenini kalıcı kayıttan türetir. Metnin okunabilir olması tüm görsellerin hazır olmasıyla aynı şey değildir; UI bu ayrımı saklama/önbellek etiketlerine yansıtır. Etiketler yalnız okuru ilgilendirdiğinde görünür ([offline_status_labels](../../lib/utils/offline_status_labels.dart)): liste satırı yalnız eksik ya da kaydedilemeyen yer imini söyler. Yalnız geçici cache'in sahip olduğu kopya otomatik bakımdır: makale şeridi onun için kapsam, görsel sayısı, bekleme nedeni ya da yeniden deneme göstermez (çevrimiçiyken sayfa canlı yüklenir; makaleyi saklamanın yolu yer imidir). Yer imi kopyası her zaman doğruyu söyler: kapsam, eksik görsel varken görsel sayısı, bekleme nedeni ve yapılabilecek iş varsa yeniden deneme. Kaydedilen gövde yalnız feed'in kısa özetiyse (`bodySource == 'rss'` ve görünür metin tam makale eşiğinin altında) yer imi "hazır" yerine yalnız özetin saklandığını söyler. Geçici "hazırlanıyor" durumu hiçbir yerde gösterilmez. Sahipsiz kaydın "bu oturumda okunabilir" uyarısı, arşiv kopyası bildirimi ve "kaydedilemedi" her zaman görünür.

İlgili regresyonlar: [saklama](../../test/s2_storage_foundation_test.dart), [hazırlık](../../test/s3_preparation_engine_test.dart), [cache seçimi](../../test/s4_temp_cache_selection_test.dart), [temizleme](../../test/s5_cleanup_lifecycle_test.dart), [makale durumu](../../test/s6_article_status_test.dart) ve [RSS yaşam döngüsü](../../test/rss_lifecycle_regression_test.dart).
