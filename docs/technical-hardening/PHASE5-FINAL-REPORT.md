# Phase 5 son raporu: üretim kabulü ve SQLite etkinleştirme hazırlığı

[Teknik sağlamlaştırma dizini](README.md) · [Görev ve kontrol listesi](PHASE5-TASK.md) · [Etkinleştirme politikası](STORAGE-ACTIVATION-POLICY.md) · [Göç doğrulaması](FINAL-MIGRATION-VERIFICATION.md) · [Yaşam döngüsü](LIFECYCLE-ACCEPTANCE.md) · [Performans](PERFORMANCE-ACCEPTANCE.md) · [Cihaz listesi](REAL-DEVICE-TEST-CHECKLIST.md) · [Platformlar](PLATFORM-MATRIX.md) · [Kalan riskler](REMAINING-RISKS.md)

Tarih: 2026-12-12. Bu rapor `feat/indexed-storage` dalındadır. Hardening dalında görev dosyası, yaşam döngüsü kabulü ve cihaz listesi var; SQLite'a özgü belgeler ve bu rapor yalnız indexed dalında.

`main`'e merge, force push, tag, release, sürüm artırma ve mağaza gönderimi yapılmadı. Üretim imza anahtarları kullanılmadı. Kabul derlemeleri tek kullanımlık bir test anahtarıyla imzalandı.

## Kararlar

| Konu | Karar | Gerekçe |
|---|---|---|
| Hardening doğruluğu | **READY WITH LIMITATIONS** | Phase 5 yaşam döngüsü hataları yeniden üretilip düzeltildi; tam suite ve CI yeşil. Fiziksel cihaz ve Windows/macOS çalışma zamanı yok; okur güncelliği deneysel (§9) |
| SQLite doğruluğu | **READY WITH LIMITATIONS** | Kimlik, sınıflandırma, worker sonuç anlamları düzeltildi. Bayrak açık tam suite, yerel Windows/macOS testleri, gerçek süreç öldürme 20/20 (15.398 onaylı yazım, kayıp yok). Cihazda çalıştırılmadı |
| Göç güvenliği | **READY WITH LIMITATIONS** | Üzerine yazma yolları kapatıldı; adım başına hata enjeksiyonu; göç öldürme 20/20; bellek sınırlı. Geri dönüş kayıpsız değil (belgelendi); cihazda büyük arşiv göç süresi ölçülmedi |
| Yaşam döngüsü doğruluğu | **READY WITH LIMITATIONS** | Altı madde incelendi; üçü yeniden üretilip düzeltildi, ikisinde hata yok, biri yeniden üretilemedi. Restore testlerinin geç işlemi kökünden çözüldü |
| Kullanıcı deneyimi | **READY WITH LIMITATIONS** | Sayfa yüklemedeki en uzun kare 647 → 69 ms (emülatör). Fiziksel cihaz, release AOT, yüksek yenileme hızı ölçülmedi |
| Fiziksel cihaz kabulü | **BLOCKED** | Ajanda cihaz yok. Kabul APK'ları, liste ve komutlar hazır; sahibin denemesini bekliyor |
| Merge hazırlığı | **PARTIALLY COMPLETE** | İki dal da CI'da yeşil ve teknik olarak merge edilebilir. Kalanlar: fiziksel cihaz kabulü ve sahibin SQLite etkinleştirme kararı |
| Üretim yayını | **BLOCKED** | Mağaza secret'ları ve üretim imzası yok (TH-041); cihaz kabulü yok |

## 1. Son dal ve commit'ler

| Dal | Başlangıç | Son | Main'in önünde |
|---|---|---|---|
| `feat/technical-hardening` | `787d162` | `fbd0ab6` (son işlevsel: `f1e3e60`) | 89 commit |
| `feat/indexed-storage` | `482d7f6` | son işlevsel `7385fe4` (kabul teslimi; ondan önce `b9950fc`); sonraki commit'ler test/araç ve belge | 130'dan fazla |

İndexed dalı hardening'in bütün commit'lerini içerir (son birleştirme `c9abee1`).

## 2. Yeniden üretilen sorunlar

Her biri için düzeltmeden önce başarısız olan bir test ya da ölçüm var.

| # | Sorun | Nasıl üretildi |
|---|---|---|
| 1 | Daha yeni şemalı / etkinleştirilmemiş / yalnız WAL'da verisi olan veritabanının üstüne boş veritabanı yazılması | 3 test eski kodda başarısız (yazım `applied`) |
| 2 | Log ağırlıklı journal'da göç belleği: 50k kayıtta 3,6 GB | Ayrı süreçte ölçüm |
| 3 | Kullanılamayan arşivin yer imli makalede "Kaydedilemedi" görünmesi | Provider testi |
| 4 | TH-026: meşgul uygulamanın yanında arka plan geçişi | UI isolate'i onay süresinden uzun meşgul edildi |
| 5 | Arka plan yazımının kapıyı bekledikten sonra uygulamayı yeniden kontrol etmemesi | Test, içteki kontrol olmadan başarısız |
| 6 | Restore testlerinden sonra kilit isteyen geç işler | `runExclusive` izi, her koşuda |
| 7 | `app_backup_test` sabit 300 ms bekleme | Phase 4: 2 çekirdekte 3 tam suite'te 2 başarısızlık |
| 8 | `rss_lifecycle` 304 grubu | Tek çekirdek + 3 meşgul döngü: 10 koşuda 2 başarısız |
| 9 | Okur/yazar adillik testi (CI'da bir kez) | Aynı yükle 20 koşuda 1, CI ile aynı imza |
| 10 | Worker: başarısız COMMIT'in `failed` raporlanması (`unknown` olmalı) | Test |
| 11 | Worker: commit'ten sonra ölen worker'ın `failed` raporlanması; sonraki isteklerin de başarısız olması | Test (yazım taze bağlantıdan okundu) |
| 12 | Bakım açlığı: 400 okuma kuyruktayken checkpoint en sona kalıyordu | Test |
| 13 | İşlem başına iptal edilmeyen 10 s zamanlayıcı | Bayrak açık suite'te widget testi |
| 14 | Kenara alınacak journal'ın log tutamağının açık kalması (Windows `rename` hatası) | Windows CI; Linux'ta `/proc/self/fd` testi |
| 15 | macOS sistem SQLite'ının `-shm`'siz WAL veritabanını salt okunur açamaması | macOS CI |
| 16 | Sayfa yüklemede uzak satırların kurulup atılması (en uzun kare) | Emülatör profili + host widget testi (10 uzak satır) |
| 17 | Durum yenilemesinin kapanmış sağlayıcıda yuvada takılı kalması (kendi gerilemem, `8257b18`) | Tam suite 20 dakika %100 CPU'da asıldı |
| 18 | İki SQLite bağlantısının yük altında birbirini aç bırakması: yazımlar busy timeout ile `failed` (onaylı kayıp yok) | Desktop CI `2b250ff` (40 yazımdan 28'i); tek çekirdek + yükte 10 koşuda 4 |

## 3. Uygulanan düzeltmeler

| Commit | Dal | Ne |
|---|---|---|
| `0e0b539` | indexed | Kalıcı arka uç kimliği, sınıflandırıcı, kalıcı hata kaydı, her durumda sıfırlama |
| `52988f0` | indexed | Makale ekranında "arşiv güncelleniyor / açılamıyor" (en, tr, es) |
| `fdd6127` | indexed | Adım başına göç hatası testleri, v1 → SQLite uçtan uca |
| `82f625f` | indexed | Akışlı log, geçici dosyayla doğrulama (göç belleği) |
| `c4b13da` | indexed | Worker: `unknown` korunur, ölen worker değiştirilir, bakım sırası |
| `102c057` | indexed | Hazırlama ve bağışçı aramasında worker tarafı filtre |
| `b4a5f04` | indexed | İşlem zamanlayıcısının iptali |
| `084ab40` | indexed | Log tutamağı sızıntısı; okuma-yazma sınıflandırma |
| `1e0ed70`, `eadad6c` | indexed | SQLite açık CI iş akışı |
| `fa42988` | hardening | TH-025, TH-026 |
| `7a641bf` / `4218eaa` | iki dal | TH-027: fabrika ayarı görsel önbellekleri boşaltır |
| `6b4d70c` | hardening | Kapı sonrası uygulama kontrolü |
| `8257b18`, `b373190` | hardening | Takip edilmeyen işler `idle`'a girdi; kendi gerilemesi düzeltildi |
| `613c00d`, `3942f4d` | hardening | İki zamanlamaya bağlı testin açık senkronizasyonu |
| `db67787` | hardening | Yalıtılmış kabul derlemesi (`-Pacceptance=true`) |
| `f1e3e60` | hardening | Sayfa yüklemede merkezin korunması |
| `b9950fc` | indexed | Bağlantılar arası adil yazma kilidi devri (yükte 6/10 → 10/10) |

## 4. Arka uç etkinleştirme politikası

Ayrıntı: [STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md). Yetkili arka uç diskte olandır, derleme bayrağı değil:
- Veritabanı varsa SQLite seçilir. Yalnız etkin olarak açılır; desteklenmeyen, bozuk, etkinleştirilmemiş ya da bilinmeyen durumda kapalı kalır, asla üstüne yazılmaz.
- Bayrak yalnız göçü başlatma iznidir.
- Etkin veritabanının yanında bir journal varsa: yalnız göç kaynağının kalıntısı ya da boş journal silinir; eski sürümün yazdıkları `.orphan-` olarak kenara alınır.
- Gerçekten eski sürüme dönüş kayıpsız değildir ve bu belgelenmiştir.

## 5. Göç ve geri dönüş

Ayrıntı: [FINAL-MIGRATION-VERIFICATION.md](FINAL-MIGRATION-VERIFICATION.md).

- **Göç adımları:** kopyalama sırasında disk dolu, checkpoint, `rename`, dizin senkronizasyonu ve kaynak silme hatalarının her biri test edildi. `rename`'den önceki hatalar hiçbir şeyi etkinleştirmez; sonrakiler bir sonraki çağrıda toparlanır. Dizin senkronizasyonu başarısızsa kaynak, bir senkronizasyon başarılı olana kadar silinmez (`7385fe4`).
- **Bellek:** 50k kayıt / 50k değişiklikte 3.649 MB → 432 MB.
- **Kalıcı hatalar:** işlem başına bir kez denenir. Kaynak hasarlıysa kaydedilir ve journal yetkili kalır.
- **Geri dönüş:** veritabanı eski sürümde görünmez. Eski sürümün yazdıkları sonra içeri alınmaz, `.orphan-` olarak saklanır.

## 6. Fabrika ayarı doğrulaması

Sıfırlama, testlerde şu durumların hepsinde temizler: etkin, desteklenmeyen, WAL'lı bozuk veritabanı; bayrak kapalıyken etkinleştirme sonrası (yetim journal dahil); kalıcı göç hatası (journal derlemesinde).

Silinenler:
- SQLite verisi, WAL, SHM, yarım kopya, `.migration-failed`, `.orphan-*`;
- v1, v2 ve v3 içerikleri;
- liste anlık görüntüsü;
- kurtarma kayıtları (feeds kutusunda);
- çevrimdışı medya;
- görsel önbellekler.

Sözleşme mantıksal silmedir; flash bellekte fiziksel silme iddia edilmez. Arka plan yenilemesi ve hazırlama sürerken sıfırlama, yaşam döngüsü epoch'u ve kapıyla korunuyor. Mevcut testler bayrak açık suite'te SQLite üzerinde de geçti.

## 7. Yaşam döngüsü maddeleri

Ayrıntı: [LIFECYCLE-ACCEPTANCE.md](LIFECYCLE-ACCEPTANCE.md).

| Madde | Durum |
|---|---|
| TH-025 | Düzeltildi |
| TH-026 | Yeniden üretildi, düzeltildi |
| Eşzamanlı Hive yazarları | Yeniden üretildi, düzeltildi |
| Medya indirilirken yer imi kaldırma | Yeniden üretilemedi; korumalar testle sabitlendi |
| Bekleyen sıfırlamayla açılan kapı | Hata yok |
| Fabrika ayarı kurtarması | Hata yok; TH-027 düzeltildi |

## 8. Veritabanı worker doğrulaması

- **Doğrulandı:**
  - başlatma zaman aşımı (10 s);
  - beklenmedik çıkış (bekleyen istekler sonuçlanır; commit `unknown` olur);
  - sonraki istekte yeni worker;
  - kuyruk sınırı ve yer bekleyenler;
  - `close()` bütün bekleyenleri ve yer bekleyenleri sonuçlandırır;
  - işlem zaman aşımı ve zamanlayıcı iptali;
  - bakımın 8 etkileşimli istekten sonra sıra alması.
- **Sonuç anlamları:** bilinmeyen commit sonucu hiçbir zaman kesin başarısızlık olarak raporlanmaz.
- **Bağlantılar:** her arşiv nesnesi tek bağlantılı worker kullanır. Çoklu bağlantı (iki isolate) SQLite kilitleriyle ve busy timeout'la; eşzamanlı göç ve kilitli veritabanı testleri var.

## 9. Kararsız test incelemesi

| Test | Kök sebep | Sonuç |
|---|---|---|
| `app_backup_test` restore yer imleri | Restore'un beklemediği kayıtlara sabit 300 ms | `BookmarkProvider.idle`; 2 çekirdekte 10/10 |
| `rss_lifecycle` 304 grubu | `_waitForRefresh`'in 20 ms tahmini | `lastSyncTime` sinyali; yük altında 8/10 → 10/10 |
| Restore teardown geç işi | Takip edilmeyen üç iş | Kökünden çözüldü; yeniden deneme kaldırıldı; 20/20 |
| Journal adillik testi | Bayatlamış okurun 50 ms'lik kilit bütçesi CPU açlığında iş yapılamadan doluyor; okur son commit edilmiş görünümü döndürüyor | Yük altında 20'de 1, CI imzasıyla aynı. Doğrulama gevşetilmedi. Güncellik garanti değil, deneysel |
| Eşzamanlı göç CI hatası (`087b7cd`) | Kanıtlanmadı | Olası yollar daraltıldı; yeniden üretilemedi |

**Kanıtlanmış sınırlar:**
- okur hiçbir zaman commit edilmemiş veri görmez;
- sıcak okur en fazla ~50 ms (+ zamanlama) bekler;
- yazar kuyruğu bekleyen okurlara en fazla 50 ms yol verir.

**Deneysel:** bayat okurun yazım akışı sürerken güncel görünüme yetişmesi.

## 10–13. Uygulama performansı

Ayrıntı ve ham veri: [PERFORMANCE-ACCEPTANCE.md](PERFORMANCE-ACCEPTANCE.md). Hepsi emülatör (x86_64, Android 17), profil derlemesi.

- **Açılış (`am start` TotalTime, ilk açılış):**

  | Arşiv | Journal | SQLite (göç dahil) |
  |---|---:|---:|
  | 1K | 1.604 ms | 1.179 ms |
  | 5K | 1.954 ms | 1.665 ms |
  | 10K | 2.478 ms | 2.553 ms |

  Ölçüm aracı arşivi açılışta yazdığı için ilk kare ve "liste kullanılabilir" süreleri uygulamanın kendi maliyeti değildir. Sıcak açılış ölçülmedi.
- **Kareler:**
  - kaydırma P50 ~12–13 ms, build P99 2,6–4,3 ms, bütçeyi aşan build %0,33–0,63;
  - sayfa yüklemesindeki en uzun kare 647 → 69 ms (§2 #16).
- **Çevrimdışı makale ilk kare:** 10–13 ms.
- **RAM (tepe):**

  | Arşiv | Journal | SQLite (ilk açılış, göç dahil) |
  |---|---:|---:|
  | 1K | 503 MB | 527 MB |
  | 5K | 571 MB | 603 MB |
  | 10K | 822 MB | 855 MB |
- **CPU:** yalnız örnek dağılımı ölçüldü; CPU yüzdesi ve batarya ölçülmedi.
- **Hizmetler** (host): hazırlama taraması 50k kayıtta 637 → 159 ms, UI boşluğu 238 → 4,7 ms.

## 14. SQLite açık CI

`sqlite-verify.yml`, her şey `--dart-define=DONDURMA_INDEXED_STORAGE=true` ile:
- tam suite;
- Android APK/AAB + JDK 17 lint + üç ABI'de `libsqlite3.so`;
- Linux release + başsız çalıştırma (etkin veritabanı oluştu, journal yok);
- Windows ve macOS'ta SQLite testleri + release;
- iOS unsigned;
- web.

| Koşu | Commit | Sonuç |
|---|---|---|
| SQLite build verification `48898679246` | `ad75e53` | Linux (kontrol kalıbı), Windows (tutamak sızıntısı), macOS (salt okunur açma) başarısız → düzeltildi |
| SQLite build verification `48900012900` | `eadad6c` | 7/7 başarılı |

Son işlevsel commit'lerin CI sonuçları (hepsi `workflow_dispatch` ya da push, yayınsız):

| Dal / commit | Branch verification (Android release + lint, iOS unsigned) | Desktop builds (analyze, tam suite, Linux/Windows/macOS) | SQLite build verification |
|---|---|---|---|
| hardening `fbd0ab6` | `48904544254` başarılı | `48904543164` başarılı | — |
| indexed `2b250ff` | `48904550605` başarılı | `48904546962` **başarısız**: §2 #18 | `48904538986` başarılı |
| indexed `b9950fc` (kalıcılık düzeltmesinden önce) | `48908657858` başarılı | `48908653760` başarılı | `48908655156` başarılı (7/7) |

## 15. Platform çalışma zamanı

Ayrıntı: [PLATFORM-MATRIX.md](PLATFORM-MATRIX.md).
- **Linux:** release uygulaması CI'da başsız çalıştırıldı ve SQLite arşivini etkinleştirdi.
- **Android:** emülatörde profil ve release (kabul derlemesi açıldı, çökme yok).
- **Windows, macOS, iOS, web:** çalıştırılmadı. Derleme ve test, çalışma zamanı kabulü değildir.

## 16. Test sayıları ve kapsam

| Dal | Tam suite | Bayrak açık | Satır kapsamı |
|---|---|---|---|
| hardening `f1e3e60` | 1.285 geçti | — | %78,4 (12.591 / 16.060) |
| indexed `b9950fc` | 1.354 geçti | 1.354 geçti | %79,1 (13.527 / 17.102, `c9abee1`'de) |
| indexed `7385fe4` / `78c6cb5` | 1.354 geçti (`7385fe4`) | 1.355 geçti (`78c6cb5`) | ölçülmedi |

20× tekrarlar (`c9abee1`, [ham](benchmarks/phase5/repeat_20x_c9abee1.txt)): `indexed_backend_identity`, `indexed_migration`, `indexed_worker_reliability`, `storage_contract`, `restore_transaction`, `journal_visibility`, `journal_recovery`, `storage_owner`, `background_publish_owner`, `anchored_feed_list` hepsi 20/20. `storage_contract` `b9950fc`'de yeniden 20/20.

## 17. Süreç öldürme

| Döngü | Commit | Sonuç |
|---|---|---|
| Journal yazarı (SIGKILL) | `c9abee1` | 20/20; 5.376 onaylı yazım, kayıp 0 |
| SQLite olağan yazımlar (SIGKILL, `CRASH_BACKEND=sqlite`) | `c9abee1` | 20/20; 15.398 onaylı yazım, kayıp 0 |
| Aynısı, adil kilit devrinden sonra | `b9950fc` | 20/20; 15.144 onaylı yazım, kayıp 0 |
| SQLite göçü (SIGKILL) | `c9abee1` | 20/20; 4 turda kurulum sırasında, 16 turda etkinleştirmeden sonra öldürüldü; hepsi doğrulandı |

Ham turlar: `benchmarks/phase5/kill_loop_*`, `migration_kill_loop_*`.

## 18. Test artifact'ları

Kalıcı dizin: `$HOME/dondurma-acceptance/` (`SHA256SUMS`, `datasets/`, `test-signing-key/`). Geçici scratchpad kopyaları geçersizdir.

| Dosya | Kaynak | Bayrak | Tür | Mimari | Boyut | SHA-256 |
|---|---|---|---|---|---:|---|
| `dondurma-acceptance-journal-f1e3e60-release-arm64.apk` | `f1e3e60` | kapalı | release (R8) | arm64-v8a | 33.258.621 B | `36b29cda1a6df67e90a8e44ceec9b37e89d93b44dc751951881d42269befb58d` |
| `dondurma-acceptance-sqlite-7385fe4-release-arm64.apk` | ağaç `78c6cb5`, işlevsel kod `7385fe4` | `DONDURMA_INDEXED_STORAGE=true` | release (R8) | arm64-v8a | 35.197.334 B | `34e4f87b242cb54cb90c6aa2960fcbca48a40c5ef06cb7bb1b6c58034c32e6ee` |

- **Ortak özellikler:** uygulama kimliği `io.devopen.dondurma.acceptance`, etiket "Dondurma (test)", sürüm 1.8.0 (23), Gradle `-Pacceptance=true`. Mevcut kurulumun yanına kurulur.
- **İmza:** iki APK da `apksigner verify --print-certs` ile doğrulandı, aynı sertifika: `CN=Dondurma acceptance test key - NOT FOR RELEASE`, SHA-256 `626a71ff5bf64509f150b6076d47be3f647e83cec19cea090399eeb212f0c6be`, SHA-1 `d22fdf7d2db007aef8471899daf53e0bcd7c9ed8`. Bu yüzden `adb install -r` journal adayından SQLite adayına veri silmeden geçer.
- **Yeniden derleme:** SQLite APK'sı kalıcılık düzeltmesinden (`7385fe4`) sonra yeniden derlendi. `b9950fc` APK'sı geçersizdir. `78c6cb5` yalnız test/araç ekler; `lib/`, `android/` ve `pubspec` farkı yok.

Bilinen sınırlar:
- widget'lar test kimliğinde güncellenmez;
- iki aday aynı kimliği paylaşır, aynı anda kurulamaz.

**APK boyutu (release, arm64):** fark 1.938.713 bayt.
- `libsqlite3.so`: 1.731.512 bayt;
- `libapp.so`: +196.608 bayt;
- kalan ~10 KB zip meta verisi.

Phase 4'teki 3,4 MB'lık açıklanamayan fark profil derlemesinde ölçülmüştü; release derlemede fark tamamen açıklanıyor.

## 19. Cihaz kabul listesi

[REAL-DEVICE-TEST-CHECKLIST.md](REAL-DEVICE-TEST-CHECKLIST.md), beş bölüm:
- **A:** temiz kurulum performans karşılaştırması (aynı veri seti, aynı ekran, aynı kaydırma betiği);
- **B:** journal → SQLite yerinde göç;
- **C:** göç sonrası veri bütünlüğü;
- **D:** yedek, geri yükleme, önbellek temizleme, fabrika ayarı.
- **E:** gerçek akışlarla işlevsel kontroller (yenileme, arka plan, Türkçe arama, yenileme sırasında zorla durdurma, okundu işaretleri). Yalnız geçti/kaldı, karşılaştırma yok.

Sentetik veri seti release derlemede yedekten geri yükleme ile içe aktarılır (`tool/acceptance/synthetic_backup.dart`). Büyük ham arşiv tohumlaması profil derlemesi gerektirir; sebebi listede.

## Kabul teslimi: yayının kalıcılığı

`_retireSource`, etkin bulunan bir veritabanının kaynağını dizini senkronize etmeden önce siliyordu. Rename'den sonraki senkronizasyon başarısız olup sonraki deneme kaynağı silerse, yayının kalıcılığı kanıtlanmadan tek kalıcı kopya gidiyordu.

`7385fe4` ile iki yol da (`_activate` ve `_retireSource`) önce `_syncPublished` çağırıyor. Senkronizasyon başarısızsa kaynak kalır.

Regresyon testi düzeltmeden önce başarısızdı. Doğrulama:

Adillik ve eşzamanlı göç sınırları ([REMAINING-RISKS](REMAINING-RISKS.md) madde 4–5) açık kalır; yeşil CI onları çözmüş saymaz.


| Suite | Commit | Sonuç |
|---|---|---|
| Tam suite, bayrak kapalı | `7385fe4` | 1.354 geçti |
| Tam suite, bayrak açık | `78c6cb5` | 1.355 geçti |
| `indexed_migration_test` ×10 | `78c6cb5` | 10/10 |
| Göç kill loop (SIGKILL, [ham](benchmarks/phase5/migration_kill_loop_20_rounds_78c6cb5.txt)) | `78c6cb5` | 20/20 (16 etkin, 3 kurulurken, 1 başlamadan öldürüldü) |

Üretimde geri alma politikası: [STORAGE-ACTIVATION-POLICY](STORAGE-ACTIVATION-POLICY.md#üretimde-geri-alma).

## 20. Kalan yayın engelleri

1. Mağaza secret'ları ve üretim imzası (TH-041).
2. Fiziksel Android kabulü (liste hazır).
3. SQLite'ı üretimde açma kararı (sahip). Ön koşul: geri dönüş politikasının kabulü.
4. Windows, macOS ve iOS'ta çalışma zamanı denemesi.
5. Okur güncelliğinin yalnız deneysel olması ve eşzamanlı göç CI hatasının kanıtlanmamış kökü (doğruluk engeli değil, izlenecek risk).

Tam liste: [REMAINING-RISKS.md](REMAINING-RISKS.md).
