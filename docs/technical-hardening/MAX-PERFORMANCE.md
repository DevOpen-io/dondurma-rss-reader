# Ulaşılabilir maksimum performans ve neden daha fazlası olamaz

[Teknik sağlamlaştırma dizini](README.md) · Ham veri: [benchmarks/max/](benchmarks/max/)

Yöntem: her metrik için aynı donanımda, uygulamanın **hiç iş yapmadığı** durum ölçüldü. Bu "taban" (floor), **bu makinede ve bu ölçüm koşullarında** aynı işi aynı dayanıklılıkla yapan bir uygulamanın geçemeyeceği sınırdır. Dondurma ile taban arasındaki fark, bu koşullarda mümkün olan en fazla iyileşmedir.

> **Phase 3 düzeltmesi:** Tabanlar evrensel değildir. Özellikle `fsync` maliyeti diske, dosya sistemine ve cihaza göre değişir; ~1 ms bu makinenin (NVMe, btrfs) ölçümüdür, telefonlar için bir taban iddia edilmez. Burada ölçülen hızların bir kısmı, kilitsiz okuyucuların onaylanmamış yazımları görebildiği bir tasarımla alınmıştı. Düzeltmeden sonraki sayılar: [PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md).

Ortam:

- **Android:** yalıtılmış AVD, Android 17, x86_64, yazılım GPU (swiftshader), release ya da profile build.
- **Host:** i7-13650HX, btrfs disk, Flutter 3.50.2.
- **Commit:** `5f58405` (kod `230ef7d`).

## 1. Açılış (cold start)

**Taban:** aynı emülatörde, aynı release modunda, yalnız siyah bir `ColoredBox` çizen **boş bir Flutter uygulaması** (`io.example.floor.empty_app`, 14,6 MB APK). Her Flutter uygulaması en az şunu yapmak zorundadır: süreç oluşturma, Android Activity, Flutter engine ve Dart VM başlatma, bir kare çizme. Boş uygulama yalnız bunu yapar.

| Ölçüm (medyan) | Boş uygulama (taban) | Dondurma | Fark | Yöntem |
|---|---:|---:|---:|---|
| Soğuk açılış, `am start -W` TotalTime | **300 ms** (IQR 294–318) | **864 ms** (IQR 803–925) | +564 ms (2,9×) | dönüşümlü, n=15 |
| Sıcak açılış | **33 ms** | **51 ms** | +18 ms | n=15 |
| Süreç başlangıcı → Dart `main()` | 111 ms | 135 ms | +24 ms | logcat zaman damgaları, n=8 |
| `main()` → Flutter ilk karesi | 1,5 ms | 99,5 ms | +98 ms | aynı |
| İlk kare → Android "Displayed" | 245 ms | 684 ms | +439 ms | aynı |
| İlk kare rasterize (profile, `--trace-startup`) | 262 / 300 / 303 ms | 722 ms | +~440 ms | n=3 / n=1 (diğer Dondurma koşuları tool tarafında takıldı) |

`main()` içi dağılım (release, n=6 medyan):

- `Hive.initFlutter` 46,9 ms (dizin yolu platform kanalından)
- `settings` 9,7 ms, `feeds` 4,7 ms, `bookmarks` 2,6 ms
- lifecycle gate 7,3 ms
- bildirim init 1,4 ms
- arka plan kaydı 2,0 ms
- ilk kare kurulumu 39,5 ms

**Neden 300 ms'den hızlı olamaz:** Boş uygulama, her Flutter uygulamasının yapmak zorunda olduğu işin tamamından ibarettir. Dondurma bu işin hepsini yapar, üstüne kendi işini ekler. Dolayısıyla Dondurma'nın soğuk açılışı bu emülatörde **hiçbir koşulda 300 ms'nin altına inemez**. Mümkün olan en fazla kazanç 564 ms'dir (2,9×), ve bu sınır ancak uygulama hiçbir şey göstermeseydi ulaşılabilirdi.

**Gerçekçi tavan:** Kalan farkın büyük kısmı (+439 ms), Dondurma'nın gerçek ilk ekranının (onboarding: çok sayıda chip, metin ve gömülü font) ilk kez rasterize edilmesi. Bu emülatörde GPU yazılımla taklit ediliyor (swiftshader), bu yüzden bu sayı gerçek bir telefonun GPU'sunu temsil etmez ve gerçek cihazda ölçülmesi gerekir. Kalan iki parçanın da kendi tabanları var:

- **Dart tarafındaki +98 ms:** En azından ayarların okunması gerekir (tema, dil, onboarding durumu ilk ekranı belirliyor). `settings` kutusunu açmak tek başına ~10 ms.
- **`main()` öncesi +24 ms:** Eklenti kayıtları ve daha büyük AOT snapshot'ın yüklenmesi; özellikleri kaldırmadan sıfırlanamaz.

## 2. Depolama: bir kayıt değişikliği (ekranı donduran asıl iş)

**Taban:** Çökmeye dayanıklı (crash-safe) ve kalıcı her değişiklik, en azından değişen baytları yeni bir dosyaya yazmalı, diske kalıcı hale getirmeli (`fsync`) ve atomik olarak yerine koymalıdır (`rename`). Bunu yapmayan bir tasarım, çökmede veriyi kaybetmeyi ya da yarım kayıt göstermeyi kabul eder. Bu taban, aynı diskte doğrudan ölçüldü ([durable_floor.json](benchmarks/max/durable_floor.json), 30 örnek):

| İşlem (1.000 gerçekçi kayıt, gövde medyanı ~16 KB) | Medyan | Kaynak |
|---|---:|---|
| Mevcut tasarım: tek güncelleme | **248 ms**, bunun ~200 ms'si UI isolate'inde | [ADR-001](ADR-001-storage-body-separation.md) |
| Mevcut tasarımın yalnız disk kısmı: 21 MB'ı durable yazmak | 55,6 ms | ölçüldü |
| Body separation prototipi | **13 ms** | ADR-001 |
| **Taban:** tek kaydın gövdesini durable yazmak (16 KB + fsync + rename) | **1,20 ms** (p95 1,57) | ölçüldü |
| **Taban:** tek meta kaydını durable yazmak (660 B) | **0,97 ms** | ölçüldü |
| Aynı 16 KB, `fsync` olmadan (dayanıklı değil) | 0,11 ms | ölçüldü |

**Neden ~1 ms'den hızlı olamaz:** Değişikliğin kalıcı olduğundan emin olmak için en az bir `fsync` gerekir. Bu diskte 660 baytlık bir dosyanın bile `fsync`'i ~0,97 ms sürüyor; bu süre veri boyutuna değil, disk ve dosya sistemine bağlı. Dolayısıyla tek, bağımsız ve dayanıklı bir değişiklik bu makinede **~1 ms'nin altına inemez**. Tek istisna, birden çok değişikliği tek `fsync` altında toplamaktır (group commit). Mevcut `mutateMany` bunu yapar; o durumda değişiklik başına maliyet 1 ms / N'ye iner, ama tek tek değişikliklerde düşmez.

**UI'nin donma süresi için taban 0'dır:** Disk beklemesi ve JSON işi UI isolate'i dışında yapılabilir. Mevcut tasarım ~200 ms'yi UI isolate'inde harcıyor, prototip 5 ms'nin altında.

**Mümkün olan en fazla kazanç:** 248 ms'den ~1,2 ms'ye, yani **~200×**. Body separation bunun 19×'ini sağlıyor (13 ms). Kalan ~12 ms, indeksin (1.000 kayıtta 0,65 MB) her değişiklikte yeniden yazılmasından geliyor. Bu kalan kısım da ancak değişiklik başına tek kayıt yazan bir tasarımla (kayıt başına dosya ya da SQLite) kapanabilir; ADR-001 bunun bedellerini anlatıyor (atomik toplu değişiklik ve epoch modeli).

## 3. Liste filtreleme ve arama (10.000 makale, 2 anahtar kelime kuralı)

[filter_floor_*.json](benchmarks/max/), host VM, 3 koşu × 30 örnek:

| Ölçüm | Medyan (3 koşu) |
|---|---:|
| Gerçek `applyFeedFilters` | 27,6 / 27,8 / 28,3 ms |
| Her kuralın regex'ini her metinde bir kez çalıştırmak | 19,1 / 19,3 / 19,2 ms |
| **Taban:** her metnin her karakterini bir kez okumak | **1,52 / 1,54 / 1,54 ms** |
| Yalnız alanlara dokunmak (eşleştirme yok) | 0,06 ms |

**Neden ~1,5 ms'den hızlı olamaz:** Bir anahtar kelime metnin herhangi bir yerinde geçebilir, bu yüzden her eşleştirici her karakteri en az bir kez okumak zorundadır. 10.000 makalenin başlık ve özetlerinin tamamını bir kez okumak bu makinede 1,5 ms sürüyor.

**Mümkün olan en fazla kazanç:** 28 ms'den ~1,5 ms'ye (en fazla ~18×). Mevcut sürenin 19 ms'si Dart'ın regex motorundan geliyor. Kelimeleri tek geçişte arayan bir çok-desenli eşleştirici (Aho-Corasick) bu tabana yaklaşabilir.

Kullanıcıya etkisi küçük: sonuç önbellekte tutuluyor ve yalnız filtre girdisi değişince yeniden hesaplanıyor. 28 ms ise 10.000 makalede bile bir ekran karesinin (16,7 ms) yaklaşık iki katı. Feed başına 50 makale sınırı olduğu için 10.000 makale ancak ~200 abonelikte oluşur.

## 4. Ekran akıcılığı (FPS)

**Taban ve tavan:** FPS, ekranın yenileme hızını (60 Hz → kare başına 16,7 ms) geçemez. Her kare UI ve raster işini 16,7 ms içinde bitiriyorsa daha fazla FPS mümkün değildir.

**Ölçülmedi:** Kare başına UI ve raster süreleri için cihazda profile modda bir timeline kaydı gerekir. Bu emülatörde GPU yazılımla taklit edildiği için oradaki kare süreleri gerçek bir telefonu temsil etmez. Kaydırma akıcılığı hakkında rakam vermiyorum; gerçek bir Android cihazda profile modda ölçülmeli.

## Uygulanan iyileştirmeler ve tabana uzaklık

Ölçüldükten sonra iki alan tabana indirildi. Sayılar host VM (JIT), 3 koşu; ham veri bağlantılarda.

### Depolama ([ADR-002](ADR-002-journaled-archive.md))

Tek dosya yerine snapshot + append log, lock-file yerine kernel kilidi. Bir mutasyon yalnız değişen alanlarını ekleyip `fsync` eder. Ham veri: [benchmarks/journal/](benchmarks/journal/).

| 1.000 gerçekçi kayıt | Önce | Sonra | Taban | Tabana uzaklık |
|---|---:|---:|---:|---:|
| Tek güncelleme, süre | 215,9 ms | **1,27 ms** (170×) | ~1,0–1,2 ms (`fsync`) | 0,26 ms (ölçülen üç küçük okuma) |
| Tek güncelleme, UI donması | 153 ms | **1,6 ms** | ölçüm alt sınırı ~1–2 ms | ölçüm hassasiyetinde |
| Sıcak okuma | 74,9 ms | **0,27 ms** (277×) | — | — |
| 10.000 kayıtta tek güncelleme | 2.369 ms | **1,34 ms** (~1.770×) | ~1,0–1,2 ms | ~0,3 ms |
| Android AOT (emülatör), tek güncelleme / UI donması | — | 1,71 ms / 1,5 ms | — | — |

Tek güncelleme tabana inmiştir. Sürenin 1,01 ms'si `fsync`'li eklemedir; kalan 0,26 ms adım adım ölçüldü ve çapraz isolate tutarlılığı için gereklidir (ADR-002, döküm).

Tabana inmeyenler:

- **Seyrek compaction ve tek seferlik göç:** Host'ta UI donması ~11 ms. Android emülatöründe ise yardımcı isolate'e rağmen **144–181 ms**; sebep bilinmiyor, gerçek cihazda profil gerekir.
- **Soğuk okuma süresi değişmedi:** İlk yükleme UI'den çıkarıldı; 1k'da donma 134 ms'den 6,5 ms'ye indi.
- **10k kayıtta kilit:** Compaction kilidi ~3 s tutar.

### Liste filtresi

- **Düz ASCII anahtar kelimeler regex motorundan çıkarıldı.** Tüm kurallar, her karakteri bir kez okuyan tek bir tablo taramasıyla eşleştirilir.
- **Eşdeğerlik kanıtı:** Büyük/küçük harf katlaması her Unicode kod noktası için Dart'ın kendi RegExp motoruyla karşılaştırıldı. Buna 300.000 + 100.000 rastgele zorlu metin karşılaştırması eklendi: Kelvin `K`, uzun s `ſ`, `İ`, `ı`, surrogate çiftleri, 1000 karakter sınırı. Test: [`test/keyword_scan_equivalence_test.dart`](../../test/keyword_scan_equivalence_test.dart).
- **Türkçe karakter içeren ve regex kurallar** değişmeden RegExp ile eşleşir.
- **Tekrar ayıklama anahtarı** (URL ayrıştırma) değişmez `FeedItem` başına bir kez hesaplanır.

| 10.000 makale, 2 kural | Önce | Sonra | Taban |
|---|---:|---:|---:|
| `applyFeedFilters`, aynı liste tekrar (filtre/arama değişince) | 27,8 ms | **4,2 ms** (6,6×) | 1,55 ms (her karakteri bir kez okumak) + 0,85 ms (anahtar kelimesiz filtre hattı) ≈ 2,4 ms |
| `applyFeedFilters`, ilk geçiş (yenilemeden sonra yeni `FeedItem`'lar) | 27,8 ms | **15,0 ms** (1,9×) | ölçülmedi: her öğe için tekrar ayıklama anahtarı (URL normalizasyonu) bir kez hesaplanmalı |

Türkçe harf içeren kurallar RegExp ile eşleşmeye devam eder. Aynı 10.000 İngilizce metinde ölçüldü (3 koşu):

- Tek Türkçe kural (`çekiliş`): 2,0–2,3 ms.
- Karışık küme (`sponsored`, `çekiliş`): 5,1–5,7 ms.

Metinlerde `ç` hiç geçmediği için regex motoru hızlı atlayabiliyor. Türkçe metinlerde bu sayılar farklı olabilir; ölçülmedi.

İlk geçişte kalan ~10 ms, 10.000 bağlantının URL normalizasyonudur. Bu kod makale kimliğini belirler. Hızlandırmak kimlik değiştirme riski taşıdığından dokunulmadı.

Ham veri: [filter_floor_after_run{1,2,3}.json](benchmarks/max/). Kalan ~1,9 ms, karakter başına "bu harfle başlayan kelime var mı" tablo kontrolüdür; tabanın ölçtüğü salt okuma (XOR) bundan ucuzdur. Bir eşleştiricinin her karakteri en az bir kez sınıflandırması gerekir, bu yüzden kalan fark 2× içindedir.

## Özet: nerede ne kadar kazanç mümkün

| Alan | Başlangıç | Şimdi | Taban (geçilemez) | Durum |
|---|---:|---:|---:|---|
| Kayıt değişikliği (1.000 kayıt) | 248 ms (bu turda 216 ms), UI 153 ms | **1,27 ms**, UI ~1,6 ms | ~1,0–1,2 ms, UI 0 | tabanda; kalan 0,26 ms ölçülmüş tutarlılık okumaları |
| Soğuk açılış | 864 ms | yeniden ölçülmedi | 300 ms (boş Flutter) | açılış koduna dokunulmadı; farkın büyük kısmı ilk ekranın rasterize edilmesi, gerçek cihazda ölçülmeli |
| Filtre (10k) | 28 ms | **4,2 ms** tekrar, 15 ms ilk geçiş | ~2,4 ms (tekrar) | tekrar: tabana 2× içinde; ilk geçiş: URL normalizasyonu |
| FPS | ölçülmedi | ölçülmedi | 60 Hz (16,7 ms/kare) | gerçek cihazda profile ölçümü gerekir |
