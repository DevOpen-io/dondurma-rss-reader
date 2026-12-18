# Fiziksel cihaz kabul listesi

[Teknik sağlamlaştırma dizini](README.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md) · [Performans kabulü](PERFORMANCE-ACCEPTANCE.md) · [Etkinleştirme politikası](STORAGE-ACTIVATION-POLICY.md)

Bu liste sahibin Android telefonda yapacağı kabul denemesi içindir. Ajanın fiziksel cihazı yoktu; buradaki hiçbir madde ajan tarafından cihazda denenmedi ve hiçbir cihaz ölçümü ajan tarafından üretilmedi.

## Test derlemeleri

Dosyalar: `$HOME/dondurma-acceptance/` (sağlama toplamları `SHA256SUMS` içinde).

| Dosya | Kaynak commit | Bayrak |
|---|---|---|
| `dondurma-acceptance-journal-f1e3e60-release-arm64.apk` | `f1e3e60` (`feat/technical-hardening`) | yok (journal) |
| `dondurma-acceptance-sqlite-7385fe4-release-arm64.apk` | ağaç `78c6cb5`, işlevsel kod `7385fe4` (`feat/indexed-storage`) | `DONDURMA_INDEXED_STORAGE=true` |

- **Ortak özellikler:** release, arm64; uygulama kimliği `io.devopen.dondurma.acceptance`, etiketi "Dondurma (test)"; sürüm 1.8.0 (23).
- **İmza:** aynı tek kullanımlık test anahtarı (`CN=Dondurma acceptance test key - NOT FOR RELEASE`, SHA-256 `626a71ff…c6be`). Bu sayede SQLite adayı journal adayının üstüne `adb install -r` ile, veri silinmeden kurulur.
- **Mevcut kurulumunuz:** telefondaki Dondurma ayrı kimliktedir, bu APK'lar ona dokunmaz. Aşağıdaki her `adb` komutu yalnız `io.devopen.dondurma.acceptance` kimliğini hedefler.
- **Kullanım sınırı:** bu APK'lar mağazaya gönderilemez ve üretim sürümü sayılmaz.
- **Bilinen sınır:** test kimliğinde ana ekran widget'ları güncellenmez. Widget kabulü mağaza kimliğiyle ayrıca yapılır.

Yeniden derleme (proje kökünde, JDK 17, test anahtarı `$HOME/dondurma-acceptance/test-signing-key/acceptance.jks`, parola `acceptance`):

```bash
export ANDROID_KEYSTORE_PATH=$HOME/dondurma-acceptance/test-signing-key/acceptance.jks \
  ANDROID_KEYSTORE_PASSWORD=acceptance ANDROID_KEY_ALIAS=acceptance ANDROID_KEY_PASSWORD=acceptance
flutter build apk --release --target-platform android-arm64 --android-project-arg acceptance=true \
  [--dart-define=DONDURMA_INDEXED_STORAGE=true]   # yalnız SQLite adayı
```

## Sentetik veri seti

`$HOME/dondurma-acceptance/datasets/acceptance-backup-{1000,5000}.json`, şununla üretildi:

```bash
dart run tool/acceptance/synthetic_backup.dart 1000 acceptance-backup-1000.json
```

- **Ne:** uygulamanın kendi yedek biçiminde N yer imi. Her biri yaklaşık 4 KB metin gövdeli, görselsiz; abonelik yok. Yedekteki ayarlar: tam metin, arka plan senkronu ve bildirimler kapalı. Son ikisinin cihazda uygulandığı testle kanıtlanmadı: geri yüklemeden sonra Ayarlar'da kapalı olduklarını kontrol edin, değilse elle kapatın.
- **Belirlenimci:** aynı N için bayt bayt aynı dosya çıkar.
- **Geri yükleme:** Ayarlar → yedekten geri yükle. Her yer imi için RSS gövdesi hazır, kalıcı bir arşiv kaydı oluşur. Ağ isteği yapılmaz (test: `app_backup_test.dart`, "the synthetic acceptance backup").
- **Release derlemede çalışır:** yalnız arayüz kullanılır.
- **Neyi kapsamaz:**
  - Akış listesi. Abonelik olmadığından akış listesi boş kalır; gerçek akışların içeriği zamanla değiştiği için akış listesinde kaydırma iki derleme arasında eşdeğer bir karşılaştırma olmaz. Kaydırma ölçümü **yer imleri ekranında** yapılır.
  - 10K ve üstü arşiv ile ham journal dosyası tohumlama. Release derleme debuggable değildir, `run-as` ile dosya yerleştirilemez. Bunun için profil derlemesi ve [`tool/device_smoke/frame_smoke.dart`](../../tool/device_smoke/frame_smoke.dart) (`FRAME_SMOKE_ARCHIVE`) gerekir; o ölçüm release ölçümüyle karşılaştırılmaz.
- **Geri yükleme süresi cihazda ölçülmedi.** 5000'lik set uzun sürebilir; önce 1000 ile başlayın.

Dosyayı telefona kopyalama: `adb push $HOME/dondurma-acceptance/datasets/acceptance-backup-1000.json /sdcard/Download/`

## Ortak komutlar

```bash
P=io.devopen.dondurma.acceptance
D=$HOME/dondurma-acceptance
# Başlatıcı etkinliği: kurulumdan sonra çalıştırın (simge seçimine göre bir alias; elle yazmayın)
ACT=$(adb shell cmd package resolve-activity --brief $P | tail -1 | tr -d '\r')
cold() { for i in 1 2 3 4 5; do adb shell am force-stop $P; sleep 2; \
  adb shell am start -W -n $ACT | grep TotalTime; done; }
# Sabit kaydırma: aynı ekran, aynı sayıda, aynı mesafe (1080 px genişlik için; ekranınıza göre bir kez ayarlayın ve iki derlemede aynı bırakın)
scroll() { adb shell dumpsys gfxinfo $P reset >/dev/null; for i in $(seq 1 30); do \
  adb shell input swipe 540 1700 540 500 250; sleep 0.4; done; \
  adb shell dumpsys gfxinfo $P | sed -n '/Total frames/,/Number Frame deadline missed/p'; }
mem() { adb shell dumpsys meminfo $P | sed -n '1,30p'; }
```

Her ölçümü cihaz modeli, Android sürümü, ekran yenileme hızı, pil/şarj durumu ve derleme adıyla birlikte kaydedin.

## A. Temiz kurulum performans karşılaştırması

Aynı telefon, aynı veri seti (`acceptance-backup-1000.json`), aynı ekran ve aynı kaydırma betiği. Her aday için ayrı ayrı:

| # | Adım | Kayıt |
|---|---|---|
| A1 | `adb uninstall $P` (yalnız test kimliği), sonra `adb install $D/<aday>.apk` | — |
| A2 | Açın, karşılamayı geçin, Ayarlar → yedekten geri yükle → veri seti. Bitince yer imi sayısını not edin | Yer imi sayısı = 1000 |
| A3 | `cold` | 5 açılış süresi |
| A4 | Yer imleri ekranını açın, `scroll` | Toplam kare, janky %, P50/P90/P99 |
| A5 | `mem` (kaydırmadan hemen sonra) | Toplam PSS |
| A6 | Uçak modu; listedeki ilk, ortadaki ve son makaleyi açın | Gövde geliyor mu; algılanan gecikme |

Kural: yalnız aynı veri seti, aynı ekran ve aynı kaydırma betiğiyle alınmış sayılar karşılaştırılır. Farklı veri seti ya da mesafeyle alınan sayılar yan yana konmaz.

Neyi ölçer:
- **Arka uca duyarlı:** A3 soğuk açılış (açılışta arşiv taraması), A5 bellek ve A6 çevrimdışı makale açılışı. Gövde arşivden okunur.
- **Arka uca duyarlı değil:** A4. Yer imleri listesi Hive `bookmarks` kutusundan gelir, arşivi okumaz. A4 iki derlemede aynı sonucu vermeli; bir arayüz gerilemesi kontrolüdür, depolama karşılaştırması değildir.

## B. Journal → SQLite yerinde göç

| # | Adım | Beklenen |
|---|---|---|
| B1 | `adb uninstall $P`; `adb install $D/dondurma-acceptance-journal-f1e3e60-release-arm64.apk` | Kurulur |
| B2 | Veri setini geri yükleyin (1000; isteğe bağlı 5000). Bir yer imine etiket verin | Sayıyı not edin |
| B3 | Uygulamayı kapatın: `adb shell am force-stop $P` | — |
| B4 | `adb install -r $D/dondurma-acceptance-sqlite-7385fe4-release-arm64.apk` | "Success"; veri silinmez (aynı imza, aynı kimlik) |
| B5 | Açın (ilk açılışta göç olur) | Çökme yok; yer imleri boş görünmüyor. Bir makale açılırken "arşiv güncelleniyor" yazabilir, "Kaydedilemedi" yazmamalı |
| B6 (isteğe bağlı) | Yeniden B1–B4; B5'te açtıktan 1–2 s sonra `adb shell am force-stop $P`, sonra tekrar açın | Göç baştan ya da kaldığı yerden tamamlanır; veri kaybı yok |

## C. Göç sonrası veri bütünlüğü

| # | Adım | Beklenen |
|---|---|---|
| C1 | Yer imi sayısı | B2'deki ile aynı |
| C2 | Uçak modu; "Article 0", ortadaki ve sonuncu makale | Gövdeler tam |
| C3 | B2'de verilen etiket | Duruyor |
| C4 | Yeni bir yer imi ekleyin, birini kaldırın; zorla durdurup açın | Değişiklikler kalıcı |
| C5 | Uygulamayı 3 kez kapatıp açın | Sayılar değişmiyor |

## D. Yedek, geri yükleme, önbellek temizleme, fabrika ayarı

Yalnız sentetik veriyle yapın.

| # | Adım | Beklenen |
|---|---|---|
| D1 | Ayarlar → yedek al; dosyayı bilgisayara çekin. Sayın: `jq '.bookmarks \| length' yedek.json` | C'deki yer imi sayısı |
| D2 | Ayarlar → önbelleği temizle | Yer imleri ve gövdeleri duruyor |
| D3 | Ayarlar → fabrika ayarları | Karşılama ekranı. Yer imleri, ayarlar, çevrimdışı dosyalar ve görsel önbellek boş |
| D4 | D1'deki yedeği geri yükleyin | Yer imi sayısı D1 ile aynı, gövdeler çevrimdışı açılıyor |
| D5 | Zorla durdurup açın | Aynı |

## E. Gerçek akışlarla işlevsel kontroller (karşılaştırılamaz)

Bu maddeler gerçek RSS akışı ister. Akış içeriği zamanla değiştiği için sonuçları iki derleme arasında performans karşılaştırması olarak kullanılmaz; yalnız geçti/kaldı. A–D bittikten sonra, 2–3 herkese açık akışa abone olun.

| # | Senaryo | Beklenen |
|---|---|---|
| E1 | Aşağı çekip yenileyin | Yeni makaleler; hata mesajı yok |
| E2 | Uygulamayı arka plana alın, Wi‑Fi'de 15–30 dk bekleyin (arka plan senkronunu bunun için açın) | Açınca yeni makaleler |
| E3 | Bir kelime arayın, sonra Türkçe büyük harfli bir kelime (ör. "İSTANBUL") | Sonuçlar; büyük/küçük harf farkı yok |
| E4 | Yenileme sürerken Ayarlar → Uygulamalar → Dondurma (test) → Zorla durdur; tekrar açın | Açılıyor; veri kaybı yok |
| E5 | 20 makaleyi okundu işaretleyin, kapatıp açın | Hepsi okundu |
| E6 | Akış listesinde sonuna kadar hızlı kaydırın | Belirgin takılma yok (sayı değil, gözlem) |

## Desteklenmeyen geri dönüş (isteğe bağlı, yalnız politikayı doğrulamak için)

SQLite adayının üstüne journal APK'sı kurmak (aynı `versionCode` olduğu için `adb install -r` kabul eder) desteklenen bir geri alma değildir.
- **Beklenen davranış:** journal adayı arşivi boş görür. Veritabanına dokunmaz. SQLite adayı yeniden kurulunca veriler geri görünür; aradaki yazımlar `.orphan-` olarak kenarda kalır ve içeri alınmaz.
- **Üretimde geri alma:** SQLite'ı tanıyan ileriye uyumlu bir derlemeyle yapılır ([politika](STORAGE-ACTIVATION-POLICY.md#üretimde-geri-alma)).

## Hata durumunda

```bash
adb logcat -d | grep -i -E "flutter|dondurma|sqlite" | tail -300 > dondurma-log.txt
adb shell perfetto -o /data/misc/perfetto-traces/dondurma.pftrace -t 10s sched freq gfx view am wm
adb pull /data/misc/perfetto-traces/dondurma.pftrace
```

Release derlemede Flutter DevTools zaman çizelgesi yoktur: kareler için `gfxinfo`, ayrıntı için Perfetto kullanılır.
