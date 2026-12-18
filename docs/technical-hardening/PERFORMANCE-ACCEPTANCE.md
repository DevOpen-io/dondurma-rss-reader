# Performans kabulü (Phase 5 H)

[Teknik sağlamlaştırma dizini](README.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md) · [Phase 4 kullanıcı deneyimi](USER-EXPERIENCE-PERFORMANCE.md) · [Fiziksel cihaz listesi](REAL-DEVICE-TEST-CHECKLIST.md)

Ölçüm ortamı:
- **Cihaz:** Android emülatörü (AVD `dondurma-hardening`, Android 17, x86_64, 1080×2400), profil derlemesi.
- **Fiziksel cihaz:** yok; bu belgedeki sayılar fiziksel cihaz sonucu değildir.
- **Emülatör çizimi:** ilk tur ana makine GPU'su, A/B turu `swiftshader_indirect` yazılım GPU'su. Karşılaştırmalar yalnız aynı kip içinde yapıldı.
- **Raster süreleri:** emülatörün yazılım çizicisinden gelir, cihaz sayısı değildir.

Ölçüm aracı [`tool/device_smoke/frame_smoke.dart`](../../tool/device_smoke/frame_smoke.dart). Uygulamanın kendi `main()`'i sentetik veriyle koşar:
- 5 kaynak × 200 makale önbellekte;
- `FRAME_SMOKE_ARCHIVE` kadar kayıtlık bir journal arşivi;
- ağ trafiği yok.

Kareler Flutter `FrameTiming` ile ölçülür. Phase 5'te araca en uzun beş karenin zamanı, vsync gecikmesi ve en yakın olay (sayfa yükleme / kaydırma turu) eklendi.

Ham veri: [`benchmarks/phase5/android/`](benchmarks/phase5/android/).

## 746–823 ms'lik en kötü kare nereden geliyordu

1. **Zamanlama.** En uzun kareler, listenin sonunda yeni sayfa yüklendikten (liste uzadıktan) 3–31 ms sonra geldi. Altı senaryonun altısında ve iki arka uçta da aynı. Depolamadan bağımsız.
2. **Ayrıştırma.** Kare süresi = vsync gecikmesi + build + raster. Uzun karelerde:
   - 120–330 ms gerçek UI build vardı;
   - 400–520 ms vsync gecikmesi vardı: kare başlamadan önceki bekleme.
3. **CPU örnekleri** (VM servisi, profil derlemesi), kare pencerelerine göre kesildi:
   - Sayfa yükleme pencerelerinde iş neredeyse tamamen yeni widget kurma ve metin yerleşimiydi: `inflateWidget` / `mount` / `_firstBuild`, `FeedListItem.build`, `RenderParagraph` yerleşimi.
   - Kaydırma bittikten sonra 5 saniyede bir görülen ~520 ms'lik "kareler"in pencerelerinde ana isolate'te neredeyse hiç örnek yoktu (520 yerine ~35). Bu bekleme emülatörün vsync teslim gecikmesi, uygulama işi değil.
4. **Kök sebep.** Host'ta widget testiyle üretildi:
   - `AnchoredFeedList` her güncellemede merkezini en üstteki görünen satıra taşıyordu. Sayfa eklemede de bunu yapıyordu, oysa görünen satırların indeksi değişmiyordu.
   - Bütün çocukların sliver indeksi kayınca, Flutter'ın sliver elemanı boşalan eski indeksleri yeniden kurdu: ekranda 42–46. satırlar dururken 82–91. satırlar kurulup atıldı.
5. **Düzeltme** (`f1e3e60`, iki dalda):
   - Satır listesi mevcut merkeze ve görünen çapaya kadar değişmediyse merkez ve kaydırma konumu korunur.
   - Kimlikler aynıyken (metin ölçeği, başlık, yükseklik değişimi) eskisi gibi yeniden çapalanır.
   - Test: eklenen sayfa görünümü korur ve yalnız kapsama giren satırları kurar. Düzeltmeden önce 10 uzak satır kuruluyordu.

### Önce / sonra (aynı GPU kipi, 5.000 kayıtlık arşiv, journal)

| | Önce | Sonra |
|---|---:|---:|
| Sayfa yüklemesinden sonraki karede UI build | 129–326 ms | ≤ 37 ms |
| Kaydırmadaki en uzun build | 326 ms | 37 ms |
| En uzun kare (vsync gecikmesi dahil) | 647 ms | 69 ms |
| Kare süresi P50 / P90 | 11,9 / 13,6 ms | 11,8 / 13,2 ms |
| Build P99 | 2,6 ms | 2,9 ms |
| 16,7 ms bütçeyi aşan build | 17 kare | 1 kare |

Aynı düzeltmeyle SQLite (5.000): en uzun build 36 ms, en uzun kare 72 ms.

İki koşu farklı mesafe kaydırdı: düzeltmeden önce yeniden çapalama kaydırma koordinatlarını her sayfada değiştirdiği için araç 300 bin piksel, sonra 77 bin piksel saydı. Liste sonu ikisinde de aynı (≈ 84 bin piksel). Toplam kare sayıları bu yüzden karşılaştırılamaz; tablo olay başına kare sürelerini karşılaştırır.

## Senaryolar (düzeltmeden önce, ana makine GPU'su, ilk açılış)

SQLite satırları ilk açılışta journal'dan göçü de içerir.

| Arka uç / arşiv | `am start` (ms) | İlk kare (ms)¹ | Liste kullanılabilir (ms)¹ | Kare P50 / P90 (ms) | Build P99 (ms) | Bütçeyi aşan build | En uzun kare (ms) | En uzun build (ms) | Çevrimdışı makale ilk kare (ms) | Tepe RSS (MB) | Kaydırma sonrası RSS (MB) |
|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|
| Journal 1K | 1.604 | 353 | 800 | 12,5 / 19,0 | 2,6 | %0,33 | 678 | 354 | 10 | 503 | 359 |
| Journal 5K | 1.954 | 978 | 1.262 | 12,8 / 14,8 | 4,0 | %0,36 | 670 | 370 | 11 | 571 | 425 |
| Journal 10K | 2.478 | 1.712 | 1.993 | 12,7 / 14,2 | 2,8 | %0,38 | 663 | 345 | 10 | 822 | 528 |
| SQLite 1K | 1.179 | 370 | 833 | 12,8 / 14,6 | 3,7 | %0,34 | 735 | 383 | 10 | 527 | 369 |
| SQLite 5K | 1.665 | 958 | 1.291 | 12,7 / 18,9 | 4,3 | %0,63 | 428 | 306 | 13 | 603 | 467 |
| SQLite 10K | 2.553 | 1.714 | 2.001 | 13,3 / 19,0 | 4,3 | %0,40 | 705 | 349 | 12 | 855 | 588 |

¹ İlk açılışta araç sentetik arşivi `runApp`'ten önce diske yazar; bu süreler arşivin büyüklüğüyle birlikte o yazımı da içerir. Uygulamanın kendi açılış maliyeti değildir. Gerçek açılış için [fiziksel cihaz listesindeki](REAL-DEVICE-TEST-CHECKLIST.md) `am start -W` ölçümü, ikinci açılışta, kullanılmalıdır.

- Kaydırma P50'si 60 Hz bütçesinin içinde (~12–13 ms). Yüksek yenileme hızı (90/120 Hz) ölçülmedi; 120 FPS iddiası yok.
- Çevrimdışı makale açılışı iki arka uçta da bir kare (10–13 ms).
- SQLite'ın tepe RSS'i burada journal'dan yüksek, çünkü ilk açılıştaki göçü de içerir. Phase 4'teki göç sonrası ölçümde SQLite ~100 MB düşüktü. Göçün kendi belleği için [FINAL-MIGRATION-VERIFICATION.md](FINAL-MIGRATION-VERIFICATION.md).

## Uygulama hizmetleri

| Ölçüm | Sonuç | Kaynak |
|---|---|---|
| Göç belleği, 50k kayıt, log'da 50k değişiklik | 3.649 MB → 432 MB (süre 60 s → 92 s) | [FINAL-MIGRATION-VERIFICATION.md](FINAL-MIGRATION-VERIFICATION.md) |
| Hazırlama taraması kayıt okuması, 10k kayıt (%1 bekleyen) | 131 ms → 33 ms; en uzun UI isolate boşluğu 56 ms → 3,9 ms | [`benchmarks/phase5/queries/`](benchmarks/phase5/queries/) |
| Aynısı, 50k kayıt | 637 ms → 159 ms; en uzun UI isolate boşluğu 238 ms → 4,7 ms | aynı |

Hazırlama ölçümü host'ta (JIT), SQLite arşivinde: eski yol bütün kayıtların meta verisini UI isolate'ine taşıyıp orada süzüyordu, yeni yol worker'da süzüyor (`f`: `102c057`). 7 koşunun medyanı, eski/yeni sırayla dönüşümlü.

## Ölçülmeyenler

- Fiziksel cihaz, release AOT, yüksek yenileme hızı, düşük bellekli cihaz.
- CPU zamanı ve batarya: yalnız kare süreleri ve CPU örnek dağılımı ölçüldü, CPU yüzdesi ve enerji ölçülmedi.
- Arama, kaynak değiştirme ve yer imi oluşturma gecikmesi cihazda ölçülmedi. Arama için host ölçümleri Phase 4 FTS5 değerlendirmesinde.
- Sıcak açılış (ikinci açılış).
- Tekrarlı A/B ve güven aralıkları: her senaryo bir kez koşuldu.
- 50K arşivde emülatör kaydırması denenmedi (emülatör bu fazda bir kez GPU hatasıyla çöktü, Phase 4'te iki kez); 10K'da durduruldu.

## Yeniden üretme

```bash
emulator -avd <avd> -no-window -no-audio -no-boot-anim [-gpu swiftshader_indirect]
flutter build apk --profile --target-platform android-x64 \
  -t tool/device_smoke/frame_smoke.dart --dart-define=FRAME_SMOKE_ARCHIVE=5000 \
  [--dart-define=DONDURMA_INDEXED_STORAGE=true]
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb shell pm clear io.devopen.dondurma && adb logcat -c
adb shell am start -W -n $(adb shell cmd package resolve-activity --brief io.devopen.dondurma | tail -1 | tr -d "\r")
# "FRAME_SMOKE done" görünene kadar bekleyin
adb logcat -d | grep -o 'FRAME_SMOKE_KV .*'
```

CPU örnekleri için uygulama `flutter run --profile` ile başlatılır; VM servis adresine `package:vm_service` ile bağlanılıp `getCpuSamples` toplanır ve `scroll_worst_frames[].vsync_us` pencerelerine göre kesilir. Kullanılan betik depoya eklenmedi; yöntem bu paragraftaki gibidir.
