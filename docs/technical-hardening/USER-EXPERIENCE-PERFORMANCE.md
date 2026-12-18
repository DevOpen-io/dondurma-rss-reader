# Kullanıcı deneyimi performansı (Phase 4 K)

[Teknik sağlamlaştırma dizini](README.md) · Ham veri: [benchmarks/phase4/android/](benchmarks/phase4/android/) · Düzenek: [`tool/device_smoke/frame_smoke.dart`](../../tool/device_smoke/frame_smoke.dart)

## Ortam ve sınırlar

- **Cihaz:** Android **emülatör** (AVD `dondurma-hardening`, x86_64, başsız, host i7-13650HX). Fiziksel cihaz **ölçülmedi**. Emülatör sayıları telefon sayısı değildir.
- **Derleme:** `flutter run --profile` (AOT, profil modu). Release AOT ölçülmedi: release imzası bu makinede yok ve kullanılmadı.
- **Veri:** Sentetik. 5 besleme × 200 makale (liste) + **5.000 makalelik kalıcı arşiv** (gövde ~1,6 KB metin, yarısı yer imi). Arşiv journal v3 biçiminde tohumlanır; indeksli derleme ilk açılışta onu SQLite'a taşır.
- **Karşılaştırma:** Aynı emülatör, aynı veri. `feat/technical-hardening` (journal) ve `feat/indexed-storage` + `--dart-define=DONDURMA_INDEXED_STORAGE=true` (SQLite).
- **Kararlılık:** Emülatör iki kez çöktü (süreç sonlandı). İkinci çökmede indeksli derlemenin 5. soğuk açılışı ölçülemedi; 4 açılış raporlanıyor.

## Ne ölçüldü

Düzenek uygulamanın gerçek `main` akışını çalıştırır ve şunları kaydeder:

1. İlk kare ve listenin kullanılabilir olduğu an.
2. Açılıştaki kare süreleri (`FrameTiming`).
3. **Sürekli kaydırma:** Listenin sonuna 12 kez kadar inilir; her sonda sonraki sayfa yüklenir. Toplam ~315.000 px.
4. Arşivden bir makaleyi (çevrimdışı gövde) ve listeden bir makaleyi açma.
5. Bellek: düzenek içinden `ProcessInfo.currentRss` / `maxRss`, dışarıdan `dumpsys meminfo` PSS.

Soğuk açılış: `am force-stop`, ardından `am start -W` (`TotalTime`).

## Sonuçlar

### Soğuk açılış

Journal: 2.–5. açılış (1. açılış emülatör yeniden başladıktan hemen sonraydı, 2.168 ms; dışarıda bırakıldı). İndeksli: 1.–4. açılış (göçlü ilk çalıştırmadan sonra; 5. açılışta emülatör çöktü).

| | Journal | İndeksli (SQLite) |
|---|---:|---:|
| `am start` TotalTime | 1.084–1.144 ms (medyan 1.103) | 1.119–1.190 ms (medyan 1.146) |
| Liste kullanılabilir | 568–594 ms (medyan 586) | 616–655 ms (medyan 629) |
| Tepe RSS (kaydırma dahil) | 620–649 MB | 527–542 MB |
| Çalışma sonunda PSS | 241–244 MB | 237–241 MB |

Okuma: Açılışta fark küçük (indeksli ~40 ms daha geç). Liste, iki derlemede de ayrı dosyadaki liste anlık görüntüsünden gelir; arşivin boyutu açılış yolunda değildir. Tepe RSS'te indeksli derleme ~100 MB daha düşük: journal arşivi belleğe tamamen çözüyor.

### İlk açılış

| | Journal (tohumlama dahil) | İndeksli (5.000 kaydın göçü dahil) |
|---|---:|---:|
| İlk kare | 1.248 ms | 299 ms |
| Liste kullanılabilir | 1.564 ms | 678 ms |

Bu iki satır **karşılaştırılamaz**. Zamanlayıcı düzeneğin `main`'inde başlar ve journal'ın ilk açılışı 5.000 kaydı tohumlama süresini içerir. İndeksli ilk açılışta tohum zaten vardı. Göç bu açılışta gerçekleşti: sonraki açılışlarda yalnız `article-archive.db` (69,8 MB) var, journal kaynağı yok. Göçün ilk kareden önce mi sonra mı bittiği ayrıca ölçülmedi.

### Kare süreleri (profil, emülatör)

| Senaryo | Metrik | Journal | İndeksli |
|---|---|---:|---:|
| Sürekli kaydırma (~5.000 kare) | Toplam p50 / p90 | 10,8 / 12,4 ms | 11,1 / 18,6 ms |
| | Build p99 | 4,5 ms | 4,4 ms |
| | Bütçeyi aşan build / raster kare | 19 / 119 | 20 / 231 |
| | En kötü kare | 823 ms | 746 ms |
| Arşivden makale açma | İlk kare | 12 ms | 13 ms |
| | Toplam p90 | 15,2 ms | 16,4 ms |
| Listeden makale açma | İlk kare | 14 ms | 14 ms |

Okuma:

- Build süreleri iki derlemede aynı. Fark raster tarafında (emülatörün yazılım GPU'su); indeksli koşuda raster bütçe aşımı 2 kat. Bunun depolamadan geldiğine dair kanıt yok. Raster işi UI isolate'inde değil ve tek koşu ölçüldü. **Belirsiz** olarak raporlanıyor.
- En kötü kare (746–823 ms) iki derlemede de var. Sonraki sayfa yüklenirken tek bir uzun build; kaynağı bu fazda incelenmedi.
- Makale açma iki derlemede de bir kare içinde (12–14 ms).

## Ölçülmeyenler

- Fiziksel cihaz, release AOT, düşük bellekli cihaz.
- CPU kullanımı (yalnız kare süreleri ölçüldü).
- Arama ve filtre gecikmesi cihazda. Host ölçümleri için [REGEX-CORRECTNESS-REPORT.md](REGEX-CORRECTNESS-REPORT.md) ve indeksli dalda FTS5 değerlendirmesine bakın.
- Tekrarlı A/B ve güven aralığı (her senaryo bir kez, soğuk açılışlar 4–5 kez).

## Yeniden üretme

```bash
# Emülatör başsız: emulator -avd <avd> -no-window -no-audio
flutter run --profile -t tool/device_smoke/frame_smoke.dart -d emulator-5554 \
  --dart-define=FRAME_SMOKE_ARCHIVE=5000 \
  [--dart-define=DONDURMA_INDEXED_STORAGE=true]   # yalnız feat/indexed-storage
adb shell am force-stop io.devopen.dondurma
adb shell am start -W -n $(adb shell cmd package resolve-activity --brief io.devopen.dondurma | tail -1 | tr -d "\r")
adb logcat -d | grep FRAME_SMOKE_KV
```
