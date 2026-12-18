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
| `4e7b8e1` | `ArticleRecordStore.indexedStorage`: açık define her platformda kazanır. Define yoksa `PlatformCaps.indexedStorageByDefault` karar verir: Android, iOS, macOS, Linux, Windows açık; web yok |
| `5403884` | CI: Journal ve geri alma build'leri `=false` ile derleniyor. Runtime sürücüsü içerik hash'i ve geri alma kontrolü yapıyor |
| `12ac509`, `a88fd15` | GitHub release yalnızca açık dispatch ile, sürüm doğrulamasıyla yayımlanıyor. Main push'u yayın yapmıyor. `release-v<sürüm>+<build>` tag şeması |
| `f8007e1` | Sürüm `1.9.0+24`, `CHANGELOG.md`, mağaza notları (`changelogs/24.txt`, en/tr/es) |
| `c625c60` | Widget'ların seçici adları ayrı. Widget metinleri uygulama dilinde, arka plan yenilemesinde de |
| `e526d45` | CI: runtime göçü 100, 1K, 5K ve 10K |
| `ce8ae45` | Web: feed eklerken `RangeError` (dart2js'te `1 << 32` = 0) |
| `1dfdfa7` | Web: "Export backup" tarayıcıda indirme olarak çalışıyor |
| `45c7078` | CI: Windows kurulum paketi ve macOS DMG runner'da kuruluyor ve çalıştırılıyor |

Cihaz ve Linux kabul build'leri `e526d45`'ten alındı. Sonraki uygulama değişiklikleri:
- `ce8ae45`: feed bildirim epoch'unun rastgele sınırı `1<<32` yerine `0xFFFFFFFF`; tüm platformlar.
- `1dfdfa7`: yalnızca `kIsWeb` dalı.

Native göç, depolama ve kilit kodu `87147d9`'dan beri değişmedi.

## Platform aktivasyon yapılandırması

| build | define | davranış |
|---|---|---|
| Üretim (varsayılan) | yok | Android, iOS, macOS, Linux, Windows: Journal → SQLite göçü ilk açılışta. Web: tarayıcı depolaması, SQLite kodu pakette yok |
| Geri alma (ileriye uyumlu) | `DONDURMA_INDEXED_STORAGE=false` | Yeni göç yok. Etkin SQLite veritabanını açar, okur ve yazar. Boş journal başlatmaz. Veri silmez |
| Zorunlu açık | `=true` | Göç her platformda serbest (test ve doğrulama işleri) |

Bir platform kriterleri karşılamazsa `PlatformCaps.indexedStorageByDefault`'tan çıkarılır. O platformda Journal varsayılan olur, önceden taşınmış veritabanları yine açılır (diskteki durum yetkili).

Testler: `test/storage_activation_default_test.dart`. Tam suite 1413/1413; define yokken, `=false` ve `=true` ile.

## Göç ve veri bütünlüğü

Karşılaştırma uygulamanın kendi dışa aktarımlarıyla yapıldı:
- yer imleri alan alan, gövde SHA-256'sı;
- etiketler, okundu durumu, ayarlar, abonelikler, kategoriler ve simgeleri.

Masaüstü ve Simulator'da ayrıca SQLite `integrity_check`, anahtar hash'i ve normalize içerik hash'i (yazma `generation`'ı hariç bütün sütunlar ve gövdeler) karşılaştırıldı.

### Android (fiziksel, `io.devopen.dondurma.acceptance`, test anahtarı)

| geçiş | veri | sonuç |
|---|---|---|
| Yayındaki 1.7.0+22 (`4ed4931`, Flutter 3.47.4, test kimliği) → aday (24) | zengin 1K | Birebir aynı (1000 yer imi, 334 okundu, ayarlar, 3 abonelik, kategoriler, etiketler). Yükseltme sonrası soğuk açılış 841 ms |
| Journal `87147d9` (23) → aday (24) | zengin 5K | Birebir aynı; yeniden başlatma sonrası da |
| Aday (24) → sonraki aday (25) | aynı | Birebir aynı |
| Aday (25) → geri alma build'i (26, `=false`) | aynı | Birebir aynı |
| Geri alma build'inde yazma | | Etiket eklendi. Sonraki aday (27) etiketi aynen görüyor |
| Geri alma build'inde arşive yazma (28) → aday (29) | | Geri alma build'inde yer imine alınan yeni makale, adayda Wi-Fi kapalıyken "yalnız kaynaktaki özet saklandı" durumuyla açıldı. Kayıt SQLite arşivine yazılmış |
| Journal dışa aktarımı → temiz aday kurulumuna geri yükleme | 5K | Birebir aynı |

### Masaüstü ve Simulator (driver: `tool/ci/runtime_acceptance.py`)

| platform | ortam | 100 | 1K | 5K | 10K | 50K | sonuç |
|---|---|---|---|---|---|---|---|
| Linux | yerel, izole HOME | 1,0 s | 2,0 s | 14,2 s | 27,7 s | 133,1 s | 43/43 |
| Linux AppImage içeriği | yerel | — | ✓ | ✓ | — | — | 19/19 |
| Windows | CI VM | 1,1 s | 2,0 s | 21,7 s | 56,5 s | — | 35/35 |
| macOS (Apple Silicon) | CI VM | 2,0 s | 4,4 s | 8,9 s | 13,0 s | — | 35/35 |
| Windows kurulum paketi (sessiz kurulum, Unicode yol, kaldırma) | CI VM | — | 3,1 s | 17,7 s | — | — | 19/19 |
| macOS DMG'deki uygulama | CI VM (arm64) | — | 3,3 s | 9,9 s | — | — | 19/19 |
| iOS | Simulator (debug) | — | 11,7 s | 30,6 s | — | — | Kapılar geçti |

Her boyutta şunlar doğrulandı:
- göçün etkinleşmesi ve `integrity_check ok`;
- journal dosyalarının kaldırılması;
- yeniden başlatmada içerik hash'inin aynı kalması;
- geri alma build'inin taşınmış arşivi aynı içerikle açması ve journal başlatmaması;
- veritabanı dosyasının çıkışta serbest bırakılması.

Anahtar hash'leri her boyutta üç masaüstü platformda birebir aynı. İçerik hash'i platformlar arasında farklı, çünkü `savedAt` kayıt anını taşıyor; koşu içi karşılaştırmalar hep eşit.

## Kesintili göç

| test | ortam | sonuç |
|---|---|---|
| Hata enjeksiyonu: yetersiz alan, kopya sırasında disk dolu, checkpoint hatası, rename sonrası dizin senkronizasyonu hatası, desteklenmeyen, bozuk ve etkinleştirilmemiş veritabanı, WAL'lı bozuk veritabanı, kalıcı göç hatası kaydı, worker yaşam döngüsü, çoklu isolate ve süreç kilitleri | host | 74/74 |
| SIGKILL döngüsü (`tool/crash/run_migration_kill_loop.sh`) | host | 30/30 doğru tamamlandı. Öldürme 20 turda göç bittikten sonra, 8 turda kopya kurulurken, 2 turda başlamadan önce geldi |
| Yükseltilmiş aday açıldıktan 1,5 / 3 / 6 s sonra `force-stop`, sonra yeniden açılış | fiziksel, 5K | 3/3 birebir aynı. Öldürmenin göçün hangi aşamasına denk geldiği cihazda görülemiyor (sandbox) |

Kaynak journal, rename'in dizin senkronizasyonuyla kalıcı olduğu doğrulanmadan silinmiyor. Bu, `indexed_migration_test` içinde "the directory sync after the rename fails, on every retry too" testiyle kontrol ediliyor. Gerçek güç kaybı denenmedi; süreç öldürme ona eşdeğer sayılmaz.

## Performans: Journal ve SQLite

### Fiziksel Android, 5K zengin set, aynı telefon

| metrik | Journal `87147d9` | SQLite aday |
|---|---|---|
| Soğuk açılış medyanı (5) | 1248 ms | 1225 ms |
| Sıcak açılış (HOT, 5) | 85–110 ms | 70–115 ms |
| Boşta PSS | 325–330 MB | 307–312 MB |
| Çevrimdışı makale açma (UI dökümü dahil) | 2453–2591 ms, gövde tam | 2408–2492 ms, gövde tam |
| Geri yükleme (5K) | 13,7 s | 11,6 s |
| D-1: 20 sıcak döngü, aynı PID | — | c1→c20 +2,4 MB, medyan +0,19 MB/döngü |
| APK (arm64, test) | 35 197 334 B | 35 202 598 B |

Kaydırma kare süreleri (`gfxinfo` Flutter yüzeyini saymıyor) ve disk boyutu (`diskstats` önbellekte) bu yöntemle ölçülemedi: **NOT MEASURED**.

### Yerel Linux, release

- **Uygulama içi zaman damgaları, 5K** (main → ilk kare / süreç → ilk kare): Journal 1405–1413 / 1662–1665 ms, SQLite 1403–1424 / 1663–1679 ms. Göç sonrası ilk açılış 1651 ms. Gerileme yok.
- **Önceki pencere tabanlı ölçüm:** 5K'de 2907 ms, 50K'de 25,9 s gösterdi. Bu ölçümde süreç, bir önceki örnek SIGTERM aldıktan hemen sonra başlatılıyordu. Zaman damgalı ölçüm bunu doğrulamadı; yöntem hatası. 50K ayrıca zaman damgasıyla ölçülmedi.
- **RSS (ortalama):** 1K Journal 439 / SQLite 427 MB; 5K 461 / 515 MB; 50K 933 / 924 MB.

### Host benchmark (`tool/benchmarks/phase4_storage_compare_test.dart`, aynı işlemler)

| işlem | Journal 1K / 10K | SQLite 1K / 10K |
|---|---|---|
| İlk sayfa (en yeni 50 kayıt) | 211 / 1708 ms | 4,8 / 5,4 ms |
| Soğuk tek kayıt | 171 / 1586 ms | 0,9 / 1,3 ms |
| İlk sayfa sonrası ek RSS | +105 / +795 MB | +0,06 / +0,07 MB |
| Sıcak meta medyanı | 304 / 319 µs | 20 / 18 µs |
| Bütün kayıtlar gövdeleriyle | 8 / 49 ms | 84 / 827 ms |
| Disk | 21 / 214 MB | 23 / 236 MB |

SQLite yalnızca bütün arşivi gövdeleriyle bir kerede yüklemede yavaş. Uygulama bunu yalnızca dışa aktarmada yapıyor.

## Android widget kabulü (fiziksel, aday)

| senaryo | sonuç |
|---|---|
| Seçicide adlar (sistem dili en-US) | "Latest News" ve "Category News", ayırt edilebilir |
| Latest News ekleme | `LatestNewsWidgetReceiver` bağlandı; 50 öğe, en yenisi üstte |
| Başlık uygulama dilinde, yenileme olmadan | en "Latest news", tr "Son Eklenenler", es "Últimas noticias" |
| Satıra dokunma | Doğru makale |
| Category News ekleme | Yapılandırma ekranı "Choose a category"; "Widget" seçildi; başlık kategori adı, sayaç 6 |
| Category satırına dokunma | Doğru makale |
| Category başlığına dokunma | Uygulamayı açar (tasarım gereği; kategori ekranına derin bağlantı yok) |
| Doğal arka plan yenilemesi (uygulama kapalı, WorkManager) | Feed 17:41:11'de çekildi. Widget 17:41:29'da "haber 8"i gösterdi; başlık Türkçe kaldı; activity açılmadı |
| Kaldırma ve yeniden ekleme | Bağlı widget 0 → 1; içerik hemen güncel |

Widget satırlarındaki zaman etiketleri ("now", "10m") İngilizce kalıyor (P3).

## Diğer platform kontrolleri

- **Android bildirim izni (fiziksel):**
  - Cevapsız: pencere kapatılınca uygulama kullanılabilir.
  - Kabul: izin verildi, bir daha sorulmadı.
  - Ret: Android ikinci kez "bir daha sorma" seçeneğiyle soruyor; ikinci retten sonra `USER_FIXED`, pencere yok.
- **Android fonksiyonel (fiziksel):**
  - D-4 Türkçe kurallar (İSTANBUL, Iğdır gizli; yeniden başlatmada aynı): PASS.
  - D-5 arama ve BACK: PASS.
  - OPML dışa aktarma (3 abonelik): PASS.
  - Aynı OPML'i içe aktarma: çoğaltma yok. Yeni abonelik eklemesi bu yöntemle doğrulanmadı.
  - Önbellek temizleme sonrası yer imleri birebir: PASS.
  - Fabrika ayarlarına dönüş: PASS.
- **iOS Simulator:**
  - İzin cevapsızken 1K ve 5K göç: PASS.
  - Yeniden açılış ve arka plan → ön plan: PASS.
  - Kabul/ret dokunuşu: NOT TESTED (Simulator erişilebilirlik ağacı düğmeleri vermiyor).
  - Çevrimdışı okuma, yedekleme ve geri yükleme: NOT TESTED.
- **Web:** Firefox ve Chromium'da bütün maddeler PASS; iki web hatası düzeltildi. SQLite kodu pakette yok. Edge ve Safari kurulu değil: NOT TESTED. Kanıt: `activation/web/RESULT.txt`.
- **macOS (CI VM):** DMG'deki uygulamayla temiz başlatma ekran görüntüsünde pencere çiziliyor; D-6 sonrası siyah pencere yok. Sistem SQLite'ı kullanılıyor (pakette SQLite yok, CI denetimi). Bildirim izni kabul ve ret: NOT TESTED. Fiziksel Mac yok.

## Paketler (dry run, `e526d45`)

| paket | not |
|---|---|
| `Dondurma-v1.9.0+24-e526d45.apk` | Üretim imzası, sertifika SHA-256 `44d6bb89…` (yayındaki 1.7.0 APK ile aynı); `io.devopen.dondurma`, versionCode 24 > 22 |
| `…-windows-x64-setup.exe` | Inno Setup, kullanıcı başına kurulum |
| `…-x86_64.AppImage` | Doğrudan çalıştırma: temiz başlatma ve tek örnek PASS; içerikle göç 19/19 |
| `…-macos.dmg` | Universal ikili (x86_64 + arm64). Çalışma zamanı yalnızca arm64 runner'da (macOS 26.7.3), 19/19. x86_64 dilimi çalıştırılmadı: NOT TESTED |
| `SHA256SUMS` | Dry run artifact'ı |

Üretim imzalı dry run APK'si yalnızca 7 günlük workflow artifact'ı; yayımlanmadı.

## Sürüm

- Yayındaki son sürüm: GitHub 1.7.0+22 (`apk-v1.7.0+22-ci101`).
- `v1.8.0` tag'i var (`36636e6`), ama mağaza run'ı preflight'ta düştü; hiçbir yerde yayımlanmadı.
- Önerilen: **1.9.0+24**, tag `release-v1.9.0+24`.
  - versionCode 24, 22 ve 23'ten büyük.
  - `v*` tag'i, sahibin mağaza gönderimi onayına kadar atılmıyor.
- Google Play ve App Store'daki mevcut sürümler bu ortamdan görülemiyor (mağaza erişimi yok).
- **Secret durumu** (yalnızca adlar):
  - Android imza secret'ları (4) var.
  - Eksik: `PLAY_SERVICE_ACCOUNT_JSON`, `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROFILE_BASE64`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64`, `ASC_KEY_ID`.
  - GitHub yayını mümkün; mağaza gönderimi BLOCKED (TH-041).

## Olaylar

Fonksiyonel betiklerden biri OPML akışından sonra uygulama önde değilken "Settings" etiketine dokundu ve telefonun sistem Ayarlar uygulamasını açıp ana listesini kaydırdı.
- Hiçbir öğeye dokunulmadı.
- Kişisel hesap adını içeren ekran dökümü silindi.
- Ekran-açık, Wi-Fi ve uçak modu ayarları değişmemiş olarak doğrulandı.
- `settings-changes.log`'a yazıldı. Sonraki adımlar her dokunuştan önce ön plan kontrolüyle yapıldı.

## CI (son SHA)

| run | SHA | sonuç |
|---|---|---|
| 50331588795 Desktop builds (runtime + paketler + paket çalıştırma) | `45c7078` | analyze-test (varsayılan ve `=false`), linux, windows, macos, runtime-windows, runtime-ios-simulator, release-packages (apk, linux, windows, macos, checksums), package-runtime-windows, package-runtime-macos ✅. runtime-macos kapasite iptali, yeniden denendi (aynı kontroller DMG işinde geçti) |
| 50331595109 SQLite build verification | `45c7078` | 7/7 ✅ |
| 50331600100 Branch verification | `45c7078` | android-release-jdk17, ios-unsigned ✅ |
| 50309678040 Desktop builds | `e526d45` | runtime-windows 35/35, runtime-macos 35/35, runtime-ios-simulator ✅ |

"Not acquired by Runner" iptalleri altyapı sayıldı ve bir kez yeniden denendi.

## Platform aktivasyon kararları

Zorunlu koşullar ve her platformdaki durumları:
- **Veri kaybı yok:** her platformda sağlandı.
- **Göç tekrar başlatılabilir:** host'ta 30/30 SIGKILL ve 74 hata enjeksiyonu testi, cihazda 3/3.
- **Yedek uyumluluğu:** sağlandı.
- **Güvenli geri alma build'i:** sağlandı.
- **Kabul edilemez bellek ya da performans gerilemesi yok:** sağlandı.

| platform | karar | gerekçe | varsayılan |
|---|---|---|---|
| Android | **READY FOR SQLITE ACTIVATION** | Fiziksel cihazda yayındaki 1.7.0, Journal, aday, sonraki aday ve geri alma geçişleri birebir. Kesintili göç, D-1, widget'lar, bildirim izni ve fonksiyonel kontroller geçti. Performans eşit ya da daha iyi | açık |
| Linux | **READY FOR SQLITE ACTIVATION** | Yerel release ve AppImage içeriği: 100–50K göç, geri alma, tek örnek. Zaman damgalı ölçümde açılış eşit | açık |
| Windows | **READY WITH LIMITATIONS** | CI VM'de release ve kurulum paketi: 100–10K göç, geri alma, Unicode yol, kilit, dosya serbest bırakma. Fiziksel Windows ve elle arayüz testi yok | açık |
| macOS | **READY WITH LIMITATIONS** | CI VM'de (arm64) release ve DMG: 100–10K göç, geri alma, sistem SQLite'ı, ilk pencere çiziliyor. x86_64 çalıştırılmadı, fiziksel Mac yok, izin kabul/ret denenmedi | açık |
| iOS | **READY WITH LIMITATIONS** | Simulator'da izin cevapsızken 1K/5K göç, yeniden açılış, arka plan. Gerçek iPhone, izin kabul/ret, çevrimdışı okuma ve yedekleme denenmedi. iOS mağaza yayını zaten Apple secret'ları yüzünden BLOCKED; bir iOS sürümünden önce gerçek cihaz kabulü şart | açık |
| Web | **NOT APPLICABLE** | Indexed arşiv yok; tarayıcı depolaması | — |

iOS ya da macOS kararı değişirse yalnızca `PlatformCaps.indexedStorageByDefault` güncellenir. Önceden taşınmış veritabanları yine açılır.

## Son kararlar

| alan | karar |
|---|---|
| DATA INTEGRITY | **PASS** |
| SQLITE ACTIVATION READINESS | **READY WITH LIMITATIONS** (Android ve Linux hazır; Windows, macOS ve iOS yalnızca CI VM ya da Simulator) |
| ANDROID RELEASE READINESS | **PASS WITH LIMITATIONS**: GitHub APK hazır (üretim imzası doğrulandı); Google Play gönderimi BLOCKED (`PLAY_SERVICE_ACCOUNT_JSON` yok) |
| WINDOWS RELEASE READINESS | **PASS WITH LIMITATIONS**: kurulum paketi CI VM'de çalıştı; imzasız kurulum (SmartScreen uyarısı), fiziksel makine yok |
| LINUX RELEASE READINESS | **PASS WITH LIMITATIONS**: AppImage yerelde çalıştı; dağıtım çeşitliliği denenmedi |
| MACOS RELEASE READINESS | **PASS WITH LIMITATIONS**: DMG arm64 CI VM'de çalıştı; notarize değil, x86_64 çalıştırılmadı |
| IOS RELEASE READINESS | **BLOCKED**: Apple secret'ları yok, gerçek cihaz kabulü yok |
| WEB RELEASE READINESS | **PASS WITH LIMITATIONS**: Firefox ve Chromium PASS; Edge ve Safari denenmedi |
| MAIN MERGE READINESS | **READY**: PR CI sonucu Türkçe son raporda |
| STABLE RELEASE READINESS | **READY (GitHub stable release, Android/Windows/Linux/macOS paketleri)**; mağaza gönderimleri BLOCKED (TH-041). Sahibin tek onayı bekleniyor |

## Kalan riskler

[REMAINING-RISKS.md](REMAINING-RISKS.md), "SQLite aktivasyonu sonrası" bölümü.
