# Yol Haritası

[Ürün ve backlog](status.md) · [RSS denetim raporu](../audits/rss-engine-pr-60.md) · [Belge dizini](../README.md)

PR #60 sonrası ertelenen iyileştirmeler. Her madde ayrı PR adayıdır.

## 1. `www.` normalizasyonunu doğrulanmış eşdeğer host'larla sınırlama

**Durum:** Değerlendirildi (`feat/technical-hardening`, TH-035); öneri birleştirmeyi korumak, aşağıdaki "Yön" kullanıcı kararını bekliyor. `www.X` her zaman `X`'in sahibine ait bir alt alan adı; yanlış birleştirmenin bedeli aynı sahibin iki host'unda paylaşılan cooldown. Ayırmak ise www↔apex yönlendirmesinde 429'u cevap vermeyen host'a yazar ve aynı rate limiter'a patlamaya izin verir. Yönlendirme hedefinin host'u artık cooldown'da ayrıca kontrol edilip kaydediliyor. Testler: `test/host_key_test.dart`, `test/feed_backoff_test.dart`, `test/feed_redirect_backoff_test.dart`.

Mevcut davranış: `lib/utils/host_key.dart` `www.` ön ekini tüm domain'lerden kaldırıyor.

Reddit için doğru — `reddit.com` ↔ `www.reddit.com` aynı servis. Ancak `www.example.com` ile `example.com` teknik olarak farklı servisler olabilir; aynı cooldown/pacing kovasına düşmeleri gereksiz kısıtlama üretebilir.

**Yön:** Açık bir eşdeğer-host listesi tanımla (başlangıç: `reddit.com`). `www.` strip yalnız listedeki origin'lerde uygulanır; diğer host'larda `www.example.com` ve `example.com` ayrı kova kalır. `FeedBackoff` ve `HostPacer` aynı `hostKey`'i kullanmaya devam etsin. Uygulanırsa: eski `X:port` anahtarıyla kalıcı cooldown'lar hem `X` hem `www.X` için engellemeye devam etmeli (yükseltme sonrası koruma zayıflamasın).

## 2. Eşzamanlı extraction çağrılarında deferred marker'ı sonuç bazında tutma

**Durum:** Çözüldü (`feat/technical-hardening`). `FullTextExtractionService.extract()` çağrı başına `FullTextResult` (`extracted` / `deferred` / `failed`, varsa HTTP status) döner; `extractFullText()` aynı `String?` API'sini sarmalayıcı olarak korur. URL-paylaşımlı `_deferredUrls` / `wasDeferred` kaldırıldı; hazırlık hattı kendi çağrısının sonucunu okur. Regresyon: `test/extraction_race_test.dart`.

Önceki durum: `FullTextExtractionService._deferredUrls` session-scoped bir `Set` — aynı URL'ye yarışan iki çağrı marker'ı paylaşır.

Senaryo: A çağrısı ağa çıkıp sayfanın kendi 429'unu yer (marker temizlenir), B çağrısı cooldown'a takılıp marker'ı işaretler → iki çağrının da sonucu "deferred" gibi görünür (ya da tam tersi sıralamada A yanlışlıkla marker'ı siler). Prep tarafında sınıflama yarışa duyarlı.

**Yön:** Deferred bilgisini çağrı sonucuna taşı — örn. `extractFullText`'ten dönen bir sonuç tipi (`{html, deferred}`) ya da çağrı-başına token. Public `String?` API'sini koruyup hazırlık hattına detaylı bir varyant açmak en düşük-ripple çözüm.
