# SQLite üretim aktivasyonu: kabul raporu

Tarih: 2026-12-18. Görev: [SQLITE-ACTIVATION-TASK.md](SQLITE-ACTIVATION-TASK.md). Politika: [STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md).

Kanıtlar repo dışında, `~/dondurma-acceptance/activation/` altında. Ortamlar ayrı tutulur:
- **fiziksel**: Xiaomi Android telefon;
- **yerel**: Linux geliştirici makinesi;
- **CI VM**: GitHub runner; Windows ve macOS için sahibin onayıyla. Yerelde sanal makine yok.
- **Simulator**: iOS.

## Commit'ler

`main` `87147d9` → `feat/sqlite-activation`:

| commit | ne |
|---|---|
| `4e7b8e1` | `ArticleRecordStore.indexedStorage`: açık define her platformda kazanır; yoksa `PlatformCaps.indexedStorageByDefault` karar verir |
| `f4d8f9c` | iOS varsayılandan çıkarıldı. Aktivasyon: Android, macOS, Linux ve Windows |
| `5403884`, `498b328`, `6d22325` | CI ve sürücü: Journal ve geri alma build'leri `=false`; içerik hash'i; geri alma kontrolü; kayıtların göçle geldiğinin kanıtı; Journal aşamasının bütün kayıtları beklemesi |
| `12ac509`, `a88fd15`, `498b328` | GitHub release yalnızca açık dispatch ile yayımlanıyor, main push'u yayın yapmıyor. Dry run imzalı APK'yi artifact olarak yüklemiyor |
| `f8007e1` | Sürüm `1.9.0+24`, `CHANGELOG.md`, mağaza notları (en/tr/es) |
| `c625c60` | Widget seçici adları ayrı; widget metinleri uygulama dilinde, arka plan yenilemesinde de |
| `ce8ae45`, `1dfdfa7` | Web: feed eklerken `RangeError` (dart2js `1 << 32` = 0); "Export backup" tarayıcıda indirme |
| `e526d45`, `45c7078` | CI: runtime 100, 1K, 5K, 10K; Windows kurulum paketi ve macOS DMG runner'da kurulup çalıştırılıyor |
| `77a33d5`, `2ad55f5` | CodeQL `actions/cache-poisoning`: paket işleri önbellek kullanmıyor ve yalnızca run'ın kendi commit'ini derliyor (`inputs.sha` kaldırıldı) |
| `55068af` | Test: `rss_lifecycle_regression_test` `setUp` silmesini uygulamanın paylaşılan kayıt deposu üzerinden yapıyor (aşağıda) |

Cihaz ve Linux kabul build'leri `e526d45`'ten alındı. Sonraki uygulama değişiklikleri:
- `ce8ae45`: epoch rastgele sınırı, tüm platformlar.
- `1dfdfa7`: yalnızca web dalı.
- `f4d8f9c`: iOS varsayılanı.

Native göç, depolama ve kilit kodu `87147d9`'dan beri değişmedi.

## Platform aktivasyon yapılandırması

| build | define | davranış |
|---|---|---|
| Üretim (varsayılan) | yok | Android, macOS, Linux ve Windows: ilk açılışta Journal → SQLite. iOS: Journal (var olan veritabanı açılır). Web: tarayıcı depolaması, SQLite kodu pakette yok |
| Geri alma (ileriye uyumlu) | `DONDURMA_INDEXED_STORAGE=false` | Yeni göç yok. Etkin SQLite'ı açar, okur ve yazar. Boş journal başlatmaz. Veri silmez |
| Zorunlu açık | `=true` | Göç her platformda serbest (doğrulama işleri, iOS Simulator) |

Testler: `test/storage_activation_default_test.dart`. Tam suite 1413/1413; define yokken, `=false` ve `=true` ile (`6d22325`).

## Göç ve veri bütünlüğü

### Masaüstü (sürücü: `tool/ci/runtime_acceptance.py`)

Her boyutta kontrol edilenler:
1. Journal build'i bütün seed kayıtlarını journal'a yazdı. Her boyutta tek açılış yetti.
2. SQLite build'i arşivi etkinleştirdi; `integrity_check ok`.
3. **Kayıtlar göçle geldi:** `meta.source` dolu ve hiçbir canlı kaydın `savedAt` değeri SQLite build'inin başladığı andan sonra değil.
4. Journal dosyaları kaldırıldı.
5. Yeniden başlatmada içerik hash'i aynı (yazma `generation`'ı hariç bütün sütunlar ve gövdeler).
6. Geri alma build'i taşınmış arşivi aynı içerikle açtı ve journal başlatmadı.
7. Veritabanı dosyası çıkışta serbest bırakıldı.

| platform | ortam | SHA | 100 | 1K | 5K | 10K | 50K | sonuç |
|---|---|---|---|---|---|---|---|---|
| Linux | yerel | `e526d45` build'leri, `6d22325` sürücüsü | 1,0 s | 2,0 s | 4,0 s | 6,1 s | 28,4 s | 39/39 + 12/12 |
| Windows | CI VM | `6d22325` | 1,1 s | 3,0 s | 10,1 s | 18,3 s | — | 39/39 |
| macOS (Apple Silicon) | CI VM | `6d22325` | 2,3 s | 4,4 s | 6,6 s | 10,8 s | — | 39/39 |
| **Yayındaki 1.7.0 AppImage → 1.9.0 AppImage** | yerel | 1.7.0 `4ed4931` → `e526d45` | — | 1,0 s | 4,0 s | — | — | 21/21 |
| Windows kurulum paketi (sessiz kurulum, Unicode yol, kaldırma) | CI VM | `6d22325` | — | 3,1 s | 8,1 s | — | — | 21/21 |
| macOS DMG uygulaması | CI VM (arm64) | `6d22325` | — | 4,3 s | 9,0 s | — | — | 21/21 |

- **1.7.0'dan göç:** 1.7.0 arşivi eski tek dosya biçiminde (`…article-archive.v2.json`) yazıyor. 1.9.0 bunu v3 journal'a, oradan SQLite'a taşıdı; v2 dosyası boşaltılmış olarak kalıyor (61 bayt).
  - Bu koşudaki "geri alma" adımı 1.7.0 ile çalıştı ve kanıt sayılmaz: 1.7.0 SQLite'ı okumuyor.
  - 1.7.0'a dönen bir kullanıcı arşivini boş görür.
- **Düzeltme (önceki ölçümler):** `6d22325`'ten önceki sürücü Journal build'ini, journal dosyası 10 s değişmeyince durduruyordu. 5K, 10K ve 50K'de journal bu noktada eksikti (örneğin 10K'de yaklaşık 1.140 kayıt). Kalanı SQLite build'i açılışta kendisi kaydetti.
  - Veri eksiksizdi, ama o koşular kısmi göçtü. O koşulardaki süreler (5K 14,2 s, 10K 27,7 s, 50K 133 s) açılıştaki kaydı da içeriyor; yukarıdaki tablo düzeltilmiş ölçüm.
  - Paket koşuları `6d22325`'te düzeltilmiş sürücüyle tekrarlandı.
- Anahtar hash'leri her boyutta platformlar arasında aynı. İçerik hash'i platformlar arasında farklı (`savedAt` kayıt anı); koşu içi karşılaştırmalar hep eşit.

### Android (fiziksel, `io.devopen.dondurma.acceptance`, test anahtarı, `e526d45`)

Karşılaştırma uygulamanın kendi dışa aktarımlarıyla yapıldı:
- yer imleri alan alan, gövde SHA-256'sı;
- etiketler, okundu durumu;
- ayarlar, abonelikler, kategoriler ve simgeleri.

Veri yedekten geri yükleme ile tohumlandı (geri yükleme her yer imini kaydeder). Telefonda göçün etkinleştiği ve kayıtların göçle mi yoksa yeniden kayıtla mı geldiği **gözlenemez** (uygulama sandbox'ı). Bu sonuçlar "kullanıcıya görünen hiçbir şey kaybolmadı" anlamına gelir; içerik düzeyindeki göç kanıtı masaüstü sürücüsü ile host testleridir.

| geçiş | veri | kullanıcıya görünen sonuç |
|---|---|---|
| Yayındaki 1.7.0+22 (`4ed4931`, Flutter 3.47.4, test kimliği) → aday (24) | zengin 1K | Birebir aynı (1000 yer imi, 334 okundu, ayarlar, 3 abonelik, kategoriler, etiketler) |
| Journal `87147d9` (23) → aday (24) → sonraki aday (25) → geri alma (26, `=false`) | zengin 5K | Her adımda ve yeniden başlatmada birebir aynı |
| Geri alma build'inde etiket → aday (27) | | Etiket korundu |
| Geri alma build'inde (28) yeni makaleyi yer imine alma → aday (29), Wi-Fi kapalı | | "Yalnız kaynaktaki özet saklandı" durumuyla açıldı (arşiv kaydı SQLite'ta) |
| Journal dışa aktarımı → temiz aday kurulumu | 5K | Birebir aynı |

## Tam metin ve çevrimdışı görseller (yayın öncesi hedefli kontrol)

Önceki veri setlerinde tam metin kapalıydı ve görsel yoktu; yalnızca bu eksik kapsandı.

- **Host testi** (`test/offline_content_migration_test.dart`, `db75bc3`): gerçek hazırlama geçişi Journal deposunda tam metni çıkarır ve 11 görseli kalıcı medya havuzuna indirir (küçük resim, gömülü görsel, iki türün paylaştığı görsel).
  - SQLite'a göçten sonra gövdeler, manifestler ve her dosyanın içeriği birebir aynı.
  - Ağ yokken bir hazırlama geçişi ve temizlik çalışır; 0 dosya silinir.
  - Yeniden açılışta içerik aynı kalır.
  - Geçici önbellek üyeleri çıkarıldığında yalnızca onların görselleri (4 dosya) silinir; paylaşılan ve yer imli dosyalar kalır.
  - Dosyalar temizliğin 2 dakikalık bekleme süresinden eski yapılır; böylece karar yalnızca referanslarla verilir.
  - Define yok, `=false` ve `=true` modlarında PASS.
- **Fiziksel Android** (test telefonu, test anahtarı):
  - Kurulum: Journal derlemesi vc23 (`87147d9`), ardından aday vc30 (`cbdc2d1`; `lib/` HEAD ile aynı). Veri: tam metni açık 3 yer imi; makaleler ve görseller yerel sunucudan.
  - **Journal derlemesi:** hazırlama 3 makaleyi, küçük resimlerini ve gömülü görsellerini indirdi; "Saklama isteği" etiketleri kalktı.
  - **Adaya yükseltme:** ilk açılışta yalnızca besleme çekildi; hiçbir makale veya görsel yeniden indirilmedi. Hazır durum göçle taşındı.
  - **Uçak modu, port yönlendirme kaldırılmış (sunucuya tek istek gelmedi):** üç makalede de "Kaydedilmiş kopya hazır", 12/12 tam metin paragrafı ve gömülü görsel göründü.
  - **Çevrimdışıyken zorla kapatıp soğuk açılış:** aynı içerik.
  - **Çevrimdışı "Önbelleği Temizle":** geçici önbellek silindi; yer imleri, tam metin ve kalıcı görsel korundu.
  - Kanıt: `~/dondurma-acceptance/activation/offline-media/` (RESULT.md, ekran görüntüleri, server.log).
  - Görselin üstündeki tek "<" karakteri test HTML'inin etiket ortasından bölünmesinden kaynaklanıyor; uygulama hatası değil.

## Son baştaki (`17fc300`) paket koşusu

`6d22325`'ten sonra paket iş akışı değişti (önbellek kapalı, `inputs.sha` kaldırıldı). Bu yüzden Desktop builds `release_packages=true` ile dalın son hali üzerinde yeniden çalıştırıldı (run 50373979451):

- **Paketler ve sağlama toplamları:** Linux, macOS, Windows ve APK paketleri ile checksums başarılı. Dosya adları doğru commit'i taşıyor (`Dondurma-v1.9.0+24-17fc300-…`). Herkese açık depoda APK artifact'ı yok.
- **Windows kurulum paketi:** Kurulup çalıştırıldı, PASS.
- **`package-runtime-macos`:** GitHub "runner alınamadı" diyerek iptal etti, hiçbir adım çalışmadı. Tekrar denenmedi. Bu işin son PASS sonucu `6d22325`'teki 21/21.

`e526d45`/`6d22325` sonrasındaki commit'ler yalnızca iş akışlarını, bir testi ve belgeleri değiştiriyor; `lib/` değişmedi. Bu yüzden cihaz, çalışma zamanı ve göç kanıtları geçerliliğini koruyor.

PR CI'ında iki iş, kod dışı nedenlerle yeniden çalıştırıldı:
- `android-sqlite` bir kez yeniden çalıştırıldı: Maven Central 429 döndürmüştü.
- `macos-sqlite` iki kez yeniden çalıştırıldı: iki seferde de runner alınamadı, 0 adım çalıştı.

Son durum 20 PASS.

`=true` modunda yaşam döngüsü test dosyası, CPU yükü altında 5/5 geçti.

## PR CI'ında bulunan test hatası

`a background pass persists whole feeds too` PR'ın `=false` koşusunda düştü. Yerelde yük altında 10 koşunun 5'inde düşüyordu, yüksüz 15'te 0.

- **Kök neden** (geçici loglarla izlendi): Test `setUp`'ı kayıtları ayrı bir `ArticleRecordStore.forBox` örneğiyle siliyordu. Arka plan geçişi ise dönemi paylaşılan `ArticleRecordStore.of` örneğinden okuyordu. Bu örneğin kilitsiz okuması, Journal kilidi meşgulken (önceki testin geç biten işi) en fazla 100 ms (`_maxStaleness`) önbellekteki görünümü döndürür. Görünüm önceki testin dönemini taşıyordu.
- **Sonuç:** Geçiş bayat dönemi yakaladı. Yazma anındaki kontrol taze dönemi okuyunca, tasarım gereği güvenli tarafta kalıp anlık görüntüyü yazmadı.
- **Düzeltme:** Uygulama her yerde paylaşılan depoyu kullanıyor; test de artık öyle yapıyor. Assertion değişmedi.
- **Doğrulama:** Aynı yük altında hedef test 10'da 0 kez düştü. 10 koşunun 2'si aynı dosyadaki başka bir testte düştü (aşağıdaki yan gözlem).
- **Ters yön** (yazma anında bayat okuma, sıfırlamadan sonra eski dönemin geçmesi): Ana koruma epoch kontrolü değil. Arka plan yazımı `publishFromBackground` → `publishInEra` yaşam döngüsü bileti ile yapılır; sıfırlama bileti geçersiz kılar ve yazım yapılmaz (`test/lifecycle_publication_test.dart`). Epoch kontrolü ikinci katmandır. Bayat okuma yalnızca Journal modunda olur, en fazla 100 ms sürer ve kilit meşgulken oluşur. Önceden vardı; `REMAINING-RISKS.md`'ye kaydedildi.
- **Ürün kodu değişmedi.**
- **Yan gözlem:** Aynı dosyadaki zamanlamaya duyarlı `subscriptions on the same host are fetch-paced` testi, bütün çekirdekleri meşgul eden yapay yük altında 10'da 2 düştü. Değişmeyen, önceden var olan bir test; CI'da düşmedi.

## Kesintili göç

| test | ortam | sonuç |
|---|---|---|
| Hata enjeksiyonu (74 test) | host | 74/74. Kapsam: yetersiz alan, kopya sırasında disk dolu, checkpoint hatası, rename sonrası dizin senkronizasyonu hatası, desteklenmeyen/bozuk/etkinleştirilmemiş veritabanı, WAL'lı bozuk veritabanı, kalıcı göç hatası kaydı, worker yaşam döngüsü, çoklu isolate ve süreç kilitleri |
| SIGKILL döngüsü | host | 30/30 doğru tamamlandı, içerik eşit. 20 tur göç bittikten, 8 tur kopya kurulurken, 2 tur başlamadan |
| Yükseltilmiş aday açıldıktan 1,5 / 3 / 6 s sonra `force-stop`, yeniden açılış | fiziksel, 5K | 3/3 kullanıcıya görünen veri birebir. Hangi aşamaya denk geldiği görülemiyor |

Kaynak journal, rename'in dizin senkronizasyonuyla kalıcı olduğu doğrulanmadan silinmiyor (`indexed_migration_test`). Gerçek güç kaybı denenmedi; süreç öldürme ona eşdeğer sayılmaz.

## Performans: Journal ve SQLite

### Fiziksel Android, zengin 5K, aynı telefon (yedekten geri yükleme: iki tarafta da 5000 kayıt arşivde)

| metrik | Journal `87147d9` | SQLite aday |
|---|---|---|
| Soğuk açılış medyanı (5) | 1248 ms | 1225 ms |
| Sıcak açılış (HOT, 5) | 85–110 ms | 70–115 ms |
| Boşta PSS | 325–330 MB | 307–312 MB |
| Çevrimdışı makale açma (UI dökümü dahil) | 2453–2591 ms, gövde tam | 2408–2492 ms, gövde tam |
| Geri yükleme (5K) | 13,7 s | 11,6 s |
| D-1: 20 sıcak döngü, aynı PID | — | c1→c20 +2,4 MB, medyan +0,19 MB/döngü |
| APK (arm64, test) | 35 197 334 B | 35 202 598 B |

Kaydırma kare süreleri (`gfxinfo` Flutter yüzeyini saymıyor) ve disk boyutu (`diskstats` önbellekte) ölçülemedi: **NOT MEASURED**.

### Yerel Linux, release

- **Uygulama içi zaman damgaları, 5K** (süreç → ilk kare): Journal 1662–1665 ms, SQLite 1663–1679 ms, göç sonrası ilk açılış 1651 ms. Bu karşılaştırmada Journal tarafında arşivde 5000'in yalnızca 934 kaydı vardı.
- **Önceki pencere tabanlı ölçüm** (5K 2907 ms, 50K 25,9 s) yöntem hatasıdır: bir önceki örnek SIGTERM aldıktan hemen sonra başlatılıyordu ve Journal tarafı kısmi doluydu.
- **Göç sonrası RSS (sürücü, tam göç):** 1K 433 MB, 5K 543 MB, 10K 535 MB, 50K 1125 MB (yeniden başlatmada tepe 1248 MB).
- **Tam dolu Journal ile karşılaştırma** (Journal'da bütün kayıtlar; pencere tabanlı ölçüm, iki taraf aynı yöntemle):

  | | Journal 5K | SQLite 5K | Journal 50K | SQLite 50K |
  |---|---|---|---|---|
  | İlk pencere | 2912 ms | 2944 ms | 25,3 s | 25,5 s |
  | RSS ortalama | 486 MB | 517 MB (+%6) | 1005 MB | 1002 MB |
  | Arşiv diskte | 2,3 MB | 3,5 MB | 23,8 MB | 34,0 MB (+%43) |

  50K'de açılışın 25 s sürmesi iki arka uçta da aynı; 50K yer iminin önceden var olan ölçek maliyeti.

### Host benchmark (`tool/benchmarks/phase4_storage_compare_test.dart`, aynı işlemler)

| işlem | Journal 1K / 10K | SQLite 1K / 10K |
|---|---|---|
| İlk sayfa (en yeni 50 kayıt) | 211 / 1708 ms | 4,8 / 5,4 ms |
| Soğuk tek kayıt | 171 / 1586 ms | 0,9 / 1,3 ms |
| İlk sayfa sonrası ek RSS | +105 / +795 MB | +0,06 / +0,07 MB |
| Sıcak meta medyanı | 304 / 319 µs | 20 / 18 µs |
| Bütün kayıtlar gövdeleriyle | 8 / 49 ms | 84 / 827 ms |
| Disk | 21 / 214 MB | 23 / 236 MB |

## Fonksiyonel kabul (senaryo × platform)

Kısaltmalar: P = PASS, F = FAIL, B = BLOCKED, NT = NOT TESTED, NA = NOT APPLICABLE.

| senaryo | Android (fiziksel) | Linux (yerel) | Windows (CI VM) | macOS (CI VM) | iOS (Simulator) | Web (Firefox, Chromium) |
|---|---|---|---|---|---|---|
| Temiz kurulum ve ilk açılış | P | P | P (kurulum paketi) | P (DMG) | P | P |
| RSS ekleme / düzenleme / silme | P (ekleme, önceki turlarda düzenleme ve silme) | NT bu tur | NT | NT | NT | P |
| Birden fazla kaynak | P | NT | NT | NT | NT | P |
| Manuel yenileme | P | NT | NT | NT | NT | P |
| Arka plan yenileme | P (WorkManager, doğal) | NA | NA | NA | NT | NA |
| Makale okuma | P | NT | NT | NT | NT | P |
| Tam metin ve görseller | P (Journal → SQLite, çevrimdışı, yeniden başlatma, önbellek temizleme) | NT (yalnızca host testi PASS; Linux uygulamasında denenmedi) | NT | NT | NT | NT |
| Yer imi ekleme ve kaldırma | P | NT | NT | NT | NT | P |
| Kategoriler ve etiketler | P (göçte korundu; Category widget) | NT | NT | NT | NT | NT |
| Okundu / okunmadı | P (göçte korundu) | NT | NT | NT | NT | NT |
| Arama | P | NT | NT | NT | NT | P |
| Anahtar kelime kuralları (Türkçe) | P | NT | NT | NT | NT | P |
| Çevrimdışı kullanım | P | NT | NT | NT | NT | NT |
| Yedek oluşturma ve geri yükleme | P | NT bu tur | NT | NT | NT | P |
| Journal yedeğinin SQLite build'inde geri yüklenmesi | P | NT | NT | NT | NT | NA |
| OPML | P dışa aktarma; içe aktarma yalnızca çoğaltmama | NT | NT | NT | NT | NT |
| Önbellek temizleme | P | NT | NT | NT | NT | NT |
| Fabrika ayarlarına dönüş | P | NT | NT | NT | NT | NT |
| Yeniden başlatma | P | P | P | P | P | P (F5) |
| Arka plan → ön plan | P (aynı PID) | NA | NA | NA | P | NA |
| Bildirim izni kabul / ret / cevapsız | P / P / P | NA | NA | NT / NT / P (pencere çiziliyor) | NT / NT / P | NA |
| Göç 1K/5K ve bütünlük | P | P | P | P | P (`=true`, debug) | NA |

Masaüstünde arayüz senaryoları önceki turlarda 1.8 koduyla yapıldı (Linux, `FINAL-CROSS-PLATFORM-ACCEPTANCE.md`). Bu turda yalnızca göç, açılış, tek örnek ve kapanış çalıştırıldı.

## Android widget kabulü (fiziksel, aday)

| senaryo | sonuç |
|---|---|
| Seçicide adlar (sistem dili en-US) | "Latest News" ve "Category News", ayırt edilebilir |
| Latest News ekleme | `LatestNewsWidgetReceiver` bağlandı; 50 öğe, en yenisi üstte |
| Başlık uygulama dilinde, yenileme olmadan | en "Latest news", tr "Son Eklenenler", es "Últimas noticias" |
| Satıra dokunma (Latest ve Category) | Doğru makale |
| Category News ekleme | Yapılandırma ekranı "Choose a category"; başlık kategori adı, sayaç 6 |
| Category başlığına dokunma | Uygulamayı açar (tasarım gereği; kategori ekranına derin bağlantı yok) |
| Doğal arka plan yenilemesi (uygulama kapalı) | Feed 17:41:11'de çekildi. Widget 17:41:29'da güncellendi; başlık Türkçe kaldı; activity açılmadı |
| Kaldırma ve yeniden ekleme | Bağlı widget 0 → 1; içerik hemen güncel |

Widget satırlarındaki zaman etiketleri ("now", "10m") İngilizce kalıyor (P3).

## Paketler (dry run; son: `6d22325`, run 50347005946)

| paket | not |
|---|---|
| `Dondurma-v1.9.0+24-<sha>.apk` | Üretim imzası; sertifika SHA-256 `44d6bb89…`, yayındaki 1.7.0 APK ile aynı. `io.devopen.dondurma`, versionCode 24 > 22. Yerel kopya ve SHA-256 kanıt dizininde |
| `…-windows-x64-setup.exe` | Inno Setup, kullanıcı başına. CI VM'de sessiz kurulum, çalıştırma ve kaldırma |
| `…-x86_64.AppImage` | Yerelde doğrudan çalıştırma (temiz başlatma, tek örnek); içerikle göç; yayındaki 1.7.0 AppImage'ından göç |
| `…-macos.dmg` | Universal (x86_64 + arm64). Çalışma zamanı yalnızca arm64 CI VM'de (macOS 26.7.3). x86_64: NOT TESTED. İmzasız ve notarize değil |
| `SHA256SUMS` (`6d22325`) | `e17725db…05a4` DMG, `ce62f446…2fc2` Windows kurulum, `c1da65dd…f9c4` AppImage. APK SHA-256'sı iş özetinde (APK artifact olarak yüklenmiyor) |

- **Depo herkese açık.** İki dry run (`50309678040`, `50331588795`) üretim anahtarıyla imzalı 1.9.0+24 APK'sini artifact olarak bırakmıştı (giriş yapmış herkes indirebilirdi). İkisi de silindi.
- Dry run artık APK'yi yüklemiyor; imzayı iş içinde doğrulayıp SHA-256'yı özete yazıyor (`498b328`).

## Sürüm

- Yayındaki son sürüm: GitHub 1.7.0+22 (`apk-v1.7.0+22-ci101`).
- `v1.8.0` tag'i var (`36636e6`), ama mağaza run'ı preflight'ta düştü; yayımlanmadı.
- Önerilen: **1.9.0+24**, tag `release-v1.9.0+24`. `v*` mağaza tag'i sahibin mağaza onayına kadar atılmıyor.
- Google Play ve App Store'daki mevcut sürümler ve versionCode'lar bu ortamdan görülemiyor. `v1.0.3-build-…-68` gibi eski tag'ler farklı bir build numarası şemasına işaret ediyor; mağaza gönderiminden önce Play'deki en yüksek versionCode sahipçe doğrulanmalı.
- **Secret durumu** (yalnızca adlar):
  - Android imza (4) var.
  - Eksik: `PLAY_SERVICE_ACCOUNT_JSON`, `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROFILE_BASE64`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64`, `ASC_KEY_ID`.

## Platform aktivasyon kararları

| platform | karar | gerekçe | varsayılan |
|---|---|---|---|
| Android | **READY FOR SQLITE ACTIVATION** | Fiziksel cihazda yayındaki 1.7.0, Journal, aday, sonraki aday ve geri alma geçişlerinde kullanıcıya görünen veri birebir. Kesinti, D-1, widget, izin ve fonksiyonel kontroller geçti; performans eşit ya da daha iyi. İçerik düzeyinde göç kanıtı: host ve masaüstü sürücüsü | açık |
| Linux | **READY FOR SQLITE ACTIVATION** | Yerel release ve AppImage: 100–50K tam göç, kayıtların göçle geldiği kanıtlandı, geri alma, yayındaki 1.7.0'dan göç | açık |
| Windows | **READY WITH LIMITATIONS** | CI VM'de 100–10K tam göç, geri alma, Unicode yol, kurulum paketi. Fiziksel Windows ve elle arayüz testi yok | açık |
| macOS | **READY WITH LIMITATIONS** | CI VM'de (arm64) 100–10K tam göç, geri alma, sistem SQLite'ı, DMG. x86_64 çalıştırılmadı, fiziksel Mac yok, izin kabul/ret denenmedi | açık |
| iOS | **BLOCKED** | Yalnızca Simulator (`=true`, debug); izin kabul/ret, çevrimdışı okuma ve yedekleme denenmedi; göç tek yönlü. Fiziksel iPhone kabulüne kadar Journal | kapalı |
| Web | **NOT APPLICABLE** | Indexed arşiv yok | — |

## Son kararlar

| alan | karar |
|---|---|
| DATA INTEGRITY | **PASS WITH LIMITATIONS**: her ortamda veri kaybı yok; tam metin ve çevrimdışı görseller göçte birebir korunuyor (host testi + fiziksel Android). Gerçek güç kaybı denenmedi |
| SQLITE ACTIVATION READINESS | **READY WITH LIMITATIONS**: Android ve Linux hazır; Windows ve macOS CI VM; iOS kapalı |
| ANDROID RELEASE READINESS | **PASS WITH LIMITATIONS**: GitHub APK hazır; Google Play gönderimi BLOCKED (`PLAY_SERVICE_ACCOUNT_JSON`) |
| WINDOWS RELEASE READINESS | **PASS WITH LIMITATIONS**: kurulum paketi CI VM'de; imzasız (SmartScreen) |
| LINUX RELEASE READINESS | **PASS WITH LIMITATIONS**: AppImage yerelde; dağıtım çeşitliliği denenmedi |
| MACOS RELEASE READINESS | **PASS WITH LIMITATIONS**: DMG arm64 CI VM'de; notarize değil; x86_64 çalıştırılmadı |
| IOS RELEASE READINESS | **BLOCKED**: Apple secret'ları ve fiziksel cihaz kabulü yok; SQLite iOS'ta kapalı |
| WEB RELEASE READINESS | **PASS WITH LIMITATIONS**: Firefox ve Chromium PASS; Edge ve Safari denenmedi |
| MAIN MERGE READINESS | **READY**: PR CI sonucu Türkçe son raporda |
| STABLE RELEASE READINESS | **READY**: GitHub stable release (Android APK, Windows, Linux, macOS paketleri). Mağaza gönderimleri BLOCKED (TH-041). Sahibin tek onayı bekleniyor |

## Olaylar

- **Sistem Ayarlar uygulaması.** Bir fonksiyonel betik, OPML akışından sonra uygulama önde değilken "Settings" etiketine dokundu ve telefonun sistem Ayarlar uygulamasını açıp ana listesini kaydırdı.
  - Hiçbir öğeye dokunulmadı.
  - Hesap adını içeren ekran dökümü silindi.
  - Ekran-açık, Wi-Fi ve uçak modu ayarlarının değişmediği doğrulandı.
  - `settings-changes.log`'a yazıldı. Sonraki adımlar her dokunuştan önce ön plan kontrolüyle yapıldı.
- **Üretim imzalı dry run APK artifact'ları** herkese açık depoda 7 günlüğüne indirilebilir durumdaydı; silindi (yukarıda).

## Kalan riskler

[REMAINING-RISKS.md](REMAINING-RISKS.md), "SQLite aktivasyonu sonrası" bölümü.
