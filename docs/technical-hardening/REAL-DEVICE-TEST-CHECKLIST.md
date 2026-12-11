# Fiziksel cihaz kabul listesi

[Teknik sağlamlaştırma dizini](README.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md) · [Performans kabulü](PERFORMANCE-ACCEPTANCE.md)

Bu liste Android telefonda sahibin yapacağı kabul denemesi içindir. Ajanın elinde fiziksel cihaz yoktu; buradaki hiçbir madde ajan tarafından cihazda denenmedi.

## Test derlemeleri

İki kabul derlemesi aynı sürüm numarasıyla, release modunda, arm64 için derlenir:
- **Journal adayı:** `feat/technical-hardening`.
- **SQLite adayı:** `feat/indexed-storage`, `--dart-define=DONDURMA_INDEXED_STORAGE=true`.

İkisinin de:
- **Uygulama kimliği:** `io.devopen.dondurma.acceptance`.
- **Etiketi:** "Dondurma (test)".

Bu yüzden telefondaki Dondurma'nın yanına kurulurlar, onun üstüne kurulmazlar. Verileri ayrıdır; mevcut kurulumu kaldırmanız gerekmez ve önerilmez.

İmza üretim anahtarı değil, tek kullanımlık bir test anahtarıdır. Bu APK'lar mağazaya gönderilemez, mağaza sürümünün üstüne kurulamaz ve üretim sürümü sayılmaz.

Aynı uygulama kimliğini paylaştıkları için iki aday aynı anda kurulu olamaz. İkincisini kurmadan önce birincisini kaldırın; kaldırınca o adayın test verisi de silinir.

Derleme komutları (proje kökünde, JDK 17):

```bash
# Tek kullanımlık imza anahtarı (bir kez)
keytool -genkeypair -keystore /tmp/acceptance.jks -storepass acceptance \
  -keypass acceptance -alias acceptance -keyalg RSA -keysize 2048 \
  -validity 60 -dname "CN=Dondurma acceptance test key - NOT FOR RELEASE"
export ANDROID_KEYSTORE_PATH=/tmp/acceptance.jks ANDROID_KEYSTORE_PASSWORD=acceptance \
  ANDROID_KEY_ALIAS=acceptance ANDROID_KEY_PASSWORD=acceptance

# Journal adayı (feat/technical-hardening)
flutter build apk --release --target-platform android-arm64 \
  --android-project-arg acceptance=true

# SQLite adayı (feat/indexed-storage)
flutter build apk --release --target-platform android-arm64 \
  --android-project-arg acceptance=true \
  --dart-define=DONDURMA_INDEXED_STORAGE=true
```

Bilinen sınır: ana ekran widget'ları paket adıyla sınıf arar; test kimliğinde güncellenmeyebilir. Widget kabulü mağaza kimliğiyle ayrıca yapılmalıdır.

## Sentetik veri

Kişisel aboneliklerinizi kullanmayın; listedeki fabrika ayarına dönüş maddesi veriyi siler.

- **Sentetik veri:** birkaç herkese açık RSS adresi ekleyin (ör. haber siteleri), 10 kadar makaleyi yer imine alın, birkaçını çevrimdışı açın.
- **Büyük arşiv** (isteğe bağlı): [`tool/device_smoke/frame_smoke.dart`](../../tool/device_smoke/frame_smoke.dart) içindeki `FRAME_SMOKE_ARCHIVE` düzeni 5.000 kayıtlık bir journal arşivi tohumlar. Bu yalnız profil/debug derlemesinde, adb ile çalışır.

## Liste

Her madde için sonuç: geçti / kaldı / not.

| # | Senaryo | Adımlar | Beklenen |
|---|---|---|---|
| 1 | Temiz kurulum | APK'yı kurun, açın | Karşılama ekranı; çökme yok |
| 2 | Mevcut sürümden yükseltme | Önce journal adayı, abone olun, yer imi alın; sonra kaldırmadan SQLite adayını aynı kimlikle kurun (`adb install -r`). İmzalar aynıysa üstüne kurulur | Yer imleri, okundu işaretleri, çevrimdışı makaleler duruyor |
| 3 | Journal → SQLite göçü | Madde 2'den sonra ilk açılış | Göç arka planda; liste boş görünmüyor. Yer imli makale açılırken "arşiv güncelleniyor" yazabilir, "Kaydedilemedi" yazmamalı |
| 4 | Çevrimdışı makale | Uçak modu, yer imli makaleyi açın | Gövde ve görseller yerelden |
| 5 | Yer imi korunması | Uygulamayı kapatıp açın | Yer imleri aynı |
| 6 | Okundu durumu | 20 makaleyi okundu işaretleyin, kapatıp açın | Hepsi okundu |
| 7 | Yenileme | Aşağı çekin | Yeni makaleler; hata mesajı yok |
| 8 | Arka plan yenilemesi | Uygulamayı arka plana alın, 15–30 dk bekleyin (Wi‑Fi) | Bildirim (açıksa), açınca yeni makaleler |
| 9 | Sürekli kaydırma | Listenin sonuna kadar hızlı kaydırın | Belirgin takılma yok |
| 10 | Arama | Bir kelime arayın, sonra Türkçe büyük harfli bir kelime (ör. "İSTANBUL") | Sonuçlar; büyük/küçük harf farkı yok |
| 11 | Yeniden başlatma | Uygulamayı son uygulamalardan kapatıp açın | Liste hızla geliyor |
| 12 | Zorla durdurma ve kurtarma | Yenileme sürerken Ayarlar → Uygulamalar → Dondurma (test) → Zorla durdur; tekrar açın | Açılıyor; veri kaybı yok |
| 13 | Önbellek temizleme | Ayarlar → önbelleği temizle | Yer imleri duruyor; yer imi olmayan çevrimdışı kopyalar gidiyor |
| 14 | Yedek ve geri yükleme | Yedek alın, bir yer imini kaldırın, yedeği geri yükleyin | Kaldırılan yer imi geri geliyor |
| 15 | Fabrika ayarı (yalnız sentetik veri) | Ayarlar → fabrika ayarları | Karşılama ekranı; yer imleri, abonelikler, çevrimdışı dosyalar ve görsel önbellek boş |

## Performans günlükleri

USB hata ayıklama açık, bilgisayarda `adb`:

```bash
P=io.devopen.dondurma.acceptance
# Soğuk açılış (5 kez; her seferinde öncesinde force-stop)
for i in 1 2 3 4 5; do adb shell am force-stop $P; sleep 2; \
  adb shell am start -W -n $P/io.devopen.dondurma.MainActivity | grep TotalTime; done

# Kare süreleri (kaydırmadan sonra)
adb shell dumpsys gfxinfo $P reset   # önce sıfırla, sonra kaydırın
adb shell dumpsys gfxinfo $P | sed -n '/Total frames/,/Number Frame deadline missed/p'

# Bellek
adb shell dumpsys meminfo $P | sed -n '1,30p'

# Uygulama günlüğü (hata ararken)
adb logcat -d | grep -i -E "flutter|dondurma|sqlite" | tail -200 > dondurma-log.txt

# Sistem izi (Perfetto, 10 s) — açılış veya kaydırma sırasında
adb shell perfetto -o /data/misc/perfetto-traces/dondurma.pftrace -t 10s \
  sched freq gfx view am wm
adb pull /data/misc/perfetto-traces/dondurma.pftrace
```

Release derlemede Flutter DevTools zaman çizelgesi yoktur. Kare dökümü için `gfxinfo`, ayrıntı için Perfetto kullanılır. Sonuçları cihaz modeli, Android sürümü ve ekran yenileme hızıyla birlikte kaydedin.
