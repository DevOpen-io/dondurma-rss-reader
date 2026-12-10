# Performans raporu

[Teknik sağlamlaştırma dizini](README.md) · Ham veri: [benchmarks/baseline.json](benchmarks/baseline.json), [benchmarks/final.json](benchmarks/final.json), [benchmarks/comparison.csv](benchmarks/comparison.csv), [benchmarks/ab-1000/](benchmarks/ab-1000/)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

## Yöntem

- Aynı makine ([BASELINE.md](BASELINE.md)), aynı Flutter 3.50.2 / Dart 3.14.2, aynı deterministik veri setleri, aynı benchmark dosyası (`tool/benchmarks/core_bench_test.dart`, `tool/benchmarks/run.sh`).
- Baseline: `36636e6` temiz worktree'sine aynı benchmark dosyası kopyalanarak. Final: `feat/technical-hardening` HEAD.
- Mod: `flutter test` host VM (**JIT, debug-benzeri**). Sayılar commit karşılaştırması içindir; **release/cihaz performansı değildir**.
- Ölçüm başına 3 ısınma + 20 koşu (≥10.000 kayıtlık setlerde 1 + 5, seri ve sweep ölçümlerinde daha az — süreleri dakikaları bulduğu için; dosyada belirtili). Medyan, P95, P99 kaydedildi.
- İyileşme: gecikme için `(önce − sonra) / önce × 100`. ±%5 içi "değişim yok".
- Kayıt gövdeleri 2 KiB; gerçek çıkarılmış gövdeler daha büyük olabilir.

## Gürültü

Değişmeyen kod yollarında (`ArticleRecordStore` okuma/güncelleme/ekleme/listeleme — `git diff 36636e6 HEAD` bu dosyada yalnız ekleme gösteriyor; filtre ve parse yolları da etkilenmedi) iki ayrı koşu arasında **±%7–19** sapma görüldü, iki yönde de (1.000/5.000 kayıtta "yavaş", 25.000'de "hızlı"). Bunu sınamak için 1.000 kayıtlık set baseline/final **dönüşümlü** (A/B/A/B) koşuldu:

| Metrik (1.000 kayıt, medyan ms) | base #1 | head #1 | base #2 | head #2 |
|---|---:|---:|---:|---:|
| soğuk okuma | 8,38 | 8,35 | 9,22 | 9,16 |
| sıcak okuma | 2,75 | 3,11 | 3,17 | 4,05 |
| tek güncelleme | 18,78 | 19,92 | 21,71 | 20,56 |
| listeleme | 6,64 | 6,78 | 7,43 | 7,89 |
| 20 seri güncelleme | 393 | 400 | 370 | 419 |
| **cleanup sweep (değişiklik yok)** | **3.683** | **37,1** | **4.184** | **37,8** |

Aynı kodun kendi tekrarları arasında fark %10'u aşıyor; değişmeyen yollardaki farklar ölçüm gürültüsü olarak değerlendirildi. İstisna olarak *sıcak okuma* her iki çiftte de final tarafında yüksek (+%13 / +%28); kod yolu bayt bayt aynı olduğu için kod kaynaklı bir regresyon gösterilemedi, ancak **açıkça not edilir**: tekrar ölçümde sürerse incelenmeli.

## Önce / sonra (medyan)

| Metric | Before | After | Improvement | Verdict |
|---|---:|---:|---:|---|
| Cleanup sweep, 100 kayıt | 123,9 ms | 6,8 ms | %94,5 | PASS |
| Cleanup sweep, 1.000 kayıt | 3.481 ms | 38,4 ms | %98,9 | PASS |
| Cleanup sweep, 5.000 kayıt | 61.513 ms | 148,9 ms | %99,8 | PASS |
| Storage lookup (sıcak okuma, 1.000) | 2,62 ms | 2,99 ms | −%14 (gürültü bandında, yukarıya bkz.) | değişim yok (kod aynı) |
| Bookmark/okundu mutasyonu (tek güncelleme, 1.000) | 17,8 ms | 19,8 ms | −%11 (A/B'de çakışıyor) | değişim yok (kod aynı) |
| Arama, 10.000 öğe | 33,0 ms | 31,2 ms | %5,4 | değişim yok (kod aynı) |
| Arama, 50.000 öğe | 169,4 ms | 162,3 ms | %4,2 | değişim yok |
| RSS 2.0 parse, 500 öğe (860 KB) | 262,3 ms (1.906 öğe/s) | 264,2 ms (1.892 öğe/s) | −%0,7 | değişim yok |
| FeedProvider cache yükleme, 5.000 | 72,8 ms | 66,2 ms | %9,2 | değişim yok (kod aynı) |
| Okundu işaretle + filtre, 5.000 | 0,69 ms | 0,81 ms | −%18 (0,1 ms mutlak) | değişim yok (kod aynı) |
| İşlem başına `notifyListeners` (okundu/arama) | 1 | 1 | 0 | PASS |
| Cold startup | ölçülmedi | ölçülmedi | — | NOT MEASURED |
| Feed refresh 100 kaynak | ölçülmedi | ölçülmedi | — | NOT MEASURED |
| UI frame latency | ölçülmedi | ölçülmedi | — | NOT MEASURED |
| Peak RAM (uygulama) | ölçülmedi | ölçülmedi | — | NOT MEASURED |

Sweep final-only değerleri (baseline bu boyutlarda dakikalar sürdüğü için ölçülmedi): 10.000 kayıt 304,5 ms, 25.000 kayıt 643,2 ms.

`provider.mark_read_batch_x200` 1.000 öğede doygun (tüm öğeler okunduktan sonra işlem boş) — anlamlı değil.

## RAM ve CPU

Benchmark süreci için yalnız `ProcessInfo.maxRss` (süreç boyunca tepe, kümülatif) kaydedildi: baseline 748 MB, final 813 MB. Final koşusu baseline'da olmayan 10.000/25.000 kayıtlık sweep ölçümlerini de içerdiğinden bu iki değer karşılaştırılabilir değildir ve uygulama RAM'i değildir. İşlem başına CPU süresi, disk G/Ç miktarı ve kilit bekleme süresi ölçülmedi. Uygulama düzeyinde boşta/tepe RAM ve CPU kullanımı ölçülmedi (pencere açılmadı, cihaz oturumu yok).

## Build artifact boyutu (yerel)

| Artifact | Boyut |
|---|---:|
| Android release APK (test anahtarı, baseline `36636e6`) | 77,9 MB |
| Android release APK (test anahtarı, AGP 9.3.2) | 77,9 MB |
| Android release AAB (test anahtarı, AGP 9.3.2) | 75,5 MB |

## Ölçülemeyenler

Soğuk/sıcak açılış, ilk kullanılabilir UI, ilk görünür makale, gerçek refresh süresi (10–1.000 feed yerel HTTP benchmark'ı yazılmadı), tam metin çıkarma süresi, çevrimdışı makale açılışı, UI kare P95/P99, boşta RAM. Hiçbiri için tahmin verilmedi.
