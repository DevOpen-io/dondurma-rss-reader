# Dizinli depolama karşılaştırması (Phase 4 E.2, E.3, J)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-003](ADR-003-indexed-storage.md) · Ham veri: [benchmarks/phase4/compare/](benchmarks/phase4/compare/)

## Yöntem

- **Ortam:** Host VM, JIT; i7-13650HX, NVMe, btrfs (`compress=zstd:1`). Telefon sayısı değildir. Release AOT, emülatör ve fiziksel cihaz ölçümleri bu tabloda yoktur.
- **Süreç:** Journal, journal + gövde dosyaları, SQLite ve SQLite + gövde dosyaları aynı tür süreçte (`flutter test`) ölçüldü: [`tool/benchmarks/phase4_storage_compare_test.dart`](../../tool/benchmarks/phase4_storage_compare_test.dart). Her (aday, boyut) ayrı bir süreç, sırayla, art arda.
- **Drift:** Flutter'a bağlı olmayan ayrı bir pakette (`dart run`) ölçüldü: [`tool/prototypes/drift_bench`](../../tool/prototypes/drift_bench). Süreç tabanı farklı olduğu için **mutlak RSS karşılaştırılamaz**, yalnız artışlar karşılaştırılır.
- **Veri seti:** Hepsinde aynı (`storage_scaling_bench_test.dart`): gövde medyanı 16 KiB, log-normal, yarısı Türkçe; sahiplik ve medya manifesti var.
- **Dayanıklılık:** Hepsinde aynı; her onaylanan yazım fsync'li.
  - Journal: ekleme + fsync.
  - SQLite ve Drift: WAL + `synchronous=FULL`.
  - Gövde dosyaları: geçici dosya + fsync + rename + dizin fsync.
- **Ham fsync:** Her koşudan önce ölçüldü (`fsync_probe_median_us`). Çoğu koşuda 0,76–0,94 ms; iki koşuda 2,5 ve 4,2 ms. Sayılar o koşunun disk durumuyla okunmalıdır.
- **Örnek sayısı:** Sıcak okuma 200, gövde okuma 50, meta güncelleme 50, gövde güncelleme 20, toplu yazım 10; diğerleri tek ölçüm.
- **Tekrar ve istatistik:** Her (aday, boyut) bir kez koştu. Tekrarlı A/B, güven aralığı ve etki büyüklüğü **hesaplanmadı**.

### Eşdeğer işlemler

| İşlem | Anlamı | Adaylar arasında fark |
|---|---|---|
| İlk sayfa | Açılış + en yeni 50 kaydın meta verisi | Journal bunun için arşivin tamamını çözmek zorunda; dizinli adaylar 50 satır okur. **Bu, eşdeğer iş değil, eşdeğer kullanıcı isteğidir** |
| Tüm meta veri | Her kaydın meta verisi | Journal yalnız bütün kayıtları (gövdeler dahil) verebilir; öyle ölçüldü |
| Tümü + gövdeler | Her kayıt gövdesiyle | **Eşdeğer iş** (tam materyalizasyon) |
| Soğuk okuma | Yeni örnek, tek kayıt gövdesiyle | Eşdeğer |
| Sıcak meta / gövde | Tek kayıt | Journal'da gövde ayrı okunamaz; meta okuma gövdeyi de çözer |
| Güncellemeler | Kalıcı yazım | Eşdeğer dayanıklılık |

### Bellek ölçümleri

- **RSS artışı (ilk sayfa):** Açılış + ilk sayfadan hemen sonraki RSS eksi öncesi. Çöp toplayıcı yüzünden gürültülüdür, negatif de çıkabilir.
- **Tepe RSS:** Sürecin `maxRss`'i. Bu değere **tam materyalizasyon adımı da dahildir**: SQLite'ın 50k/100k'daki 1,6/3,0 GB tepesi oradan gelir, kalıcı değildir.
- **Mutlak RSS:** Süreç tabanını da içerir (`rss_process_start` ham veride).
- **Ölçülmeyenler:** Android PSS, SQLite sayfa önbelleği (varsayılan, ~2 MB) ve Dart nesne ayırmaları ayrıca ölçülmedi.

## Sonuçlar

#### 100 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 48,5 ms | 3,3 ms | 2,5 ms | 21,80 ms | 0,378 ms | 0,309 ms | 1,13 / 1,61 ms | 1,60 ms | 2,16 ms | 9,3 MB | 177 MB | 2 MB |
| Journal + gövde dosyaları (B) | 23,3 ms | 3,6 ms | 12,8 ms | 2,89 ms | 0,362 ms | 0,036 ms | 1,16 / 1,66 ms | 3,45 ms | 2,05 ms | 0,2 MB | 154 MB | 2 MB |
| SQLite (C) | 5,6 ms | 2,1 ms | 10,4 ms | 0,88 ms | 0,034 ms | 0,075 ms | 1,00 / 1,40 ms | 1,32 ms | 1,84 ms | 5,5 MB | 150 MB | 2 MB |
| Drift, aynı isolate (D) | 10,7 ms | 2,1 ms | 13,1 ms | 1,56 ms | 0,048 ms | 0,078 ms | 1,12 / 1,47 ms | 1,19 ms | 2,55 ms | 1,1 MB | 352 MB | 2 MB |
| Drift, arka plan isolate (D) | 10,3 ms | 2,3 ms | 13,2 ms | 1,93 ms | 0,110 ms | 0,129 ms | 1,39 / 1,95 ms | 1,16 ms | 4,94 ms | 1,2 MB | 352 MB | 2 MB |
| SQLite + gövde dosyaları (E) | 5,5 ms | 2,0 ms | 13,5 ms | 0,85 ms | 0,036 ms | 0,054 ms | 1,04 / 1,25 ms | 3,07 ms | 2,08 ms | 0,1 MB | 152 MB | 2 MB |

#### 1.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 207,2 ms | 16,3 ms | 9,5 ms | 154,09 ms | 0,313 ms | 0,278 ms | 1,11 / 1,96 ms | 1,61 ms | 1,76 ms | 102,8 MB | 330 MB | 21 MB |
| Journal + gövde dosyaları (B) | 51,1 ms | 14,4 ms | 65,9 ms | 8,33 ms | 0,288 ms | 0,032 ms | 1,06 / 1,71 ms | 3,35 ms | 1,60 ms | 8,5 MB | 197 MB | 21 MB |
| SQLite (C) | 4,8 ms | 13,5 ms | 82,5 ms | 0,80 ms | 0,020 ms | 0,064 ms | 1,07 / 1,45 ms | 1,26 ms | 1,59 ms | 0,1 MB | 185 MB | 23 MB |
| Drift, aynı isolate (D) | 8,7 ms | 11,6 ms | 90,8 ms | 2,80 ms | 0,028 ms | 0,072 ms | 1,17 / 1,68 ms | 1,27 ms | 1,98 ms | -4,1 MB | 360 MB | 23 MB |
| Drift, arka plan isolate (D) | 10,2 ms | 11,6 ms | 94,7 ms | 4,45 ms | 0,072 ms | 0,117 ms | 1,24 / 1,69 ms | 1,32 ms | 4,58 ms | 0,1 MB | 385 MB | 23 MB |
| SQLite + gövde dosyaları (E) | 5,1 ms | 13,5 ms | 66,6 ms | 0,86 ms | 0,019 ms | 0,035 ms | 0,95 / 1,14 ms | 2,98 ms | 1,66 ms | 0,1 MB | 173 MB | 21 MB |

#### 5.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 833,6 ms | 26,2 ms | 25,1 ms | 737,27 ms | 0,302 ms | 0,250 ms | 1,19 / 1,59 ms | 1,60 ms | 1,56 ms | 362,9 MB | 727 MB | 105 MB |
| Journal + gövde dosyaları (B) | 109,6 ms | 25,7 ms | 276,1 ms | 28,30 ms | 0,259 ms | 0,030 ms | 17,17 / 42,11 ms | 4,49 ms | 1,79 ms | 24,1 MB | 197 MB | 105 MB |
| SQLite (C) | 5,0 ms | 47,0 ms | 398,7 ms | 0,97 ms | 0,018 ms | 0,071 ms | 1,00 / 1,15 ms | 1,25 ms | 1,58 ms | 0,1 MB | 303 MB | 116 MB |
| Drift, aynı isolate (D) | 8,8 ms | 42,1 ms | 426,8 ms | 1,88 ms | 0,025 ms | 0,080 ms | 1,00 / 1,29 ms | 1,24 ms | 1,97 ms | 0,1 MB | 489 MB | 116 MB |
| Drift, arka plan isolate (D) | 9,8 ms | 47,6 ms | 441,5 ms | 4,57 ms | 0,072 ms | 0,121 ms | 1,25 / 1,54 ms | 1,34 ms | 4,33 ms | 0,0 MB | 483 MB | 116 MB |
| SQLite + gövde dosyaları (E) | 5,0 ms | 40,7 ms | 273,3 ms | 0,84 ms | 0,017 ms | 0,024 ms | 1,00 / 1,16 ms | 2,94 ms | 1,66 ms | 0,2 MB | 177 MB | 108 MB |

#### 10.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 1.599,2 ms | 52,6 ms | 50,5 ms | 1.466,77 ms | 0,282 ms | 0,242 ms | 1,10 / 1,40 ms | 1,64 ms | 1,74 ms | 391,7 MB | 1.361 MB | 214 MB |
| Journal + gövde dosyaları (B) | 155,6 ms | 45,5 ms | 535,0 ms | 58,75 ms | 0,272 ms | 0,042 ms | 1,06 / 2,04 ms | 3,58 ms | 1,75 ms | 54,9 MB | 235 MB | 213 MB |
| SQLite (C) | 5,4 ms | 76,1 ms | 810,0 ms | 1,12 ms | 0,018 ms | 0,078 ms | 0,95 / 1,16 ms | 1,21 ms | 1,65 ms | 0,1 MB | 445 MB | 236 MB |
| Drift, aynı isolate (D) | 9,7 ms | 64,2 ms | 867,5 ms | 1,96 ms | 0,026 ms | 0,081 ms | 1,07 / 1,25 ms | 1,24 ms | 2,08 ms | 0,2 MB | 650 MB | 234 MB |
| Drift, arka plan isolate (D) | 12,1 ms | 70,2 ms | 861,0 ms | 2,90 ms | 0,070 ms | 0,131 ms | 1,29 / 1,69 ms | 1,37 ms | 4,04 ms | 0,0 MB | 696 MB | 234 MB |
| SQLite + gövde dosyaları (E) | 6,6 ms | 70,9 ms | 528,7 ms | 1,16 ms | 0,017 ms | 0,026 ms | 1,08 / 1,33 ms | 2,79 ms | 1,69 ms | 0,1 MB | 198 MB | 218 MB |

#### 25.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 4.054,2 ms | 125,9 ms | 126,5 ms | 3.861,76 ms | 0,280 ms | 0,248 ms | 1,23 / 3,64 ms | 1,73 ms | 1,81 ms | 1.765,0 MB | 2.992 MB | 537 MB |
| Journal + gövde dosyaları (B) | 332,6 ms | 119,6 ms | 1.318,0 ms | 155,00 ms | 0,271 ms | 0,022 ms | 1,21 / 1,88 ms | 3,61 ms | 1,55 ms | 102,3 MB | 336 MB | 535 MB |
| SQLite (C) | 5,1 ms | 167,7 ms | 2.112,9 ms | 0,98 ms | 0,020 ms | 0,095 ms | 1,05 / 1,32 ms | 1,10 ms | 1,52 ms | 0,1 MB | 880 MB | 589 MB |
| Drift, aynı isolate (D) | 9,0 ms | 193,9 ms | 2.033,7 ms | 1,85 ms | 0,027 ms | 0,091 ms | 1,09 / 1,31 ms | 1,31 ms | 2,06 ms | 0,3 MB | 1.083 MB | 586 MB |
| Drift, arka plan isolate (D) | 11,2 ms | 176,8 ms | 2.070,6 ms | 2,45 ms | 0,067 ms | 0,133 ms | 1,31 / 1,93 ms | 1,39 ms | 3,98 ms | 0,1 MB | 1.101 MB | 586 MB |
| SQLite + gövde dosyaları (E) | 5,2 ms | 172,4 ms | 1.290,8 ms | 1,08 ms | 0,017 ms | 0,026 ms | 1,02 / 1,20 ms | 3,05 ms | 1,93 ms | 0,6 MB | 273 MB | 546 MB |

#### 50.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | 8.304,0 ms | 272,7 ms | 272,0 ms | 8.705,25 ms | 0,277 ms | 0,233 ms | 1,07 / 2,85 ms | 1,71 ms | 1,79 ms | 3.541,4 MB | 5.798 MB | 1.079 MB |
| Journal + gövde dosyaları (B) | 599,6 ms | 225,8 ms | 2.656,7 ms | 321,47 ms | 0,343 ms | 0,025 ms | 1,10 / 1,55 ms | 3,25 ms | 1,65 ms | 192,1 MB | 504 MB | 1.075 MB |
| SQLite (C) | 5,4 ms | 315,0 ms | 4.752,7 ms | 1,76 ms | 0,020 ms | 0,098 ms | 1,09 / 1,42 ms | 1,18 ms | 1,63 ms | 0,1 MB | 1.612 MB | 1.182 MB |
| Drift, aynı isolate (D) | 10,2 ms | 324,4 ms | 4.608,4 ms | 2,00 ms | 0,028 ms | 0,102 ms | 1,04 / 1,51 ms | 1,23 ms | 2,24 ms | 0,3 MB | 1.894 MB | 1.175 MB |
| Drift, arka plan isolate (D) | 10,8 ms | 279,9 ms | 4.599,5 ms | 2,53 ms | 0,070 ms | 0,155 ms | 18,16 / 31,90 ms | 16,59 ms | 16,57 ms | 0,0 MB | 2.119 MB | 1.175 MB |
| SQLite + gövde dosyaları (E) | 12,8 ms | 295,6 ms | 2.574,2 ms | 1,26 ms | 0,018 ms | 0,025 ms | 0,95 / 1,05 ms | 2,95 ms | 1,63 ms | 8,8 MB | 389 MB | 1.097 MB |

#### 100.000 kayıt

| Aday | İlk sayfa | Tüm meta veri | Tümü + gövdeler | Soğuk okuma | Sıcak meta | Gövde | Meta güncelleme medyan / p95 | Gövde güncelleme | 20'lik toplu | RSS artışı (ilk sayfa) | Tepe RSS | Disk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Journal (A) | ölçülmedi | | | | | | | | | | | |
| Journal + gövde dosyaları (B) | ölçülmedi | | | | | | | | | | | |
| SQLite (C) | 5,4 ms | 603,4 ms | 9.804,6 ms | 1,52 ms | 0,021 ms | 0,097 ms | 1,03 / 1,27 ms | 1,37 ms | 1,78 ms | 0,1 MB | 3.052 MB | 2.359 MB |
| Drift, aynı isolate (D) | 9,9 ms | 528,6 ms | 9.189,9 ms | 2,07 ms | 0,029 ms | 0,090 ms | 1,01 / 1,39 ms | 1,24 ms | 2,22 ms | 0,3 MB | 3.995 MB | 2.344 MB |
| Drift, arka plan isolate (D) | 11,0 ms | 654,6 ms | 9.548,2 ms | 2,27 ms | 0,074 ms | 0,133 ms | 1,28 / 1,95 ms | 1,34 ms | 4,19 ms | 0,4 MB | 3.425 MB | 2.344 MB |
| SQLite + gövde dosyaları (E) | 5,4 ms | 641,5 ms | 5.292,9 ms | 1,26 ms | 0,019 ms | 0,026 ms | 1,01 / 1,16 ms | 3,11 ms | 1,68 ms | 0,8 MB | 628 MB | 2.188 MB |

Journal ve aday B 100k'da koşulmadı: journal 50k'da 5,8 GB tepe RSS'e çıktı ve 100k bu makinenin belleğini zorlar.

## Okuma

1. **Tek yazımın maliyeti:** Kalıcı tek yazım bütün adaylarda fsync'e bağlı ve ~1 ms ile aynı. Mimari seçimi bunu değiştirmez.
2. **Açılış ve ilk liste:**
   - Journal kayıt sayısıyla doğrusal: 10k'da 1,6 sn, 50k'da 8,3 sn.
   - B, meta verinin tamamını çözdüğü için yine doğrusal: 50k'da 600 ms.
   - SQLite ve Drift indeksli sorguyla sabit: 100k'da bile 5–10 ms.
3. **Bellek:**
   - Journal arşivin tamamını tutuyor: 50k'da ilk sayfadan sonra +3,5 GB.
   - B, gövdeleri bellekten çıkarıyor: +192 MB.
   - SQLite ilk sayfada ~0.
4. **Tam materyalizasyon:**
   - SQLite'ta bütün gövdeleri okumak pahalı: 10k'da 810 ms, geçici ~290 MB.
   - Gövdeler dosyadaysa (E) daha ucuz: 529 ms, ~12 MB.
   - Uygulama bunu hiçbir yerde yapmamalı. Dizinli aday listeleri yalnız meta veriyle döndürür.
5. **Drift ve doğrudan SQLite:**
   - Drift aynı isolate'te doğrudan SQLite'a çok yakın: ilk sayfa +4 ms, sıcak okuma +8 µs, toplu yazım +0,4 ms.
   - Arka plan isolate'iyle her çağrı bir isolate turu ekliyor: toplu yazım ×2,5.
   - 50k'daki arka plan koşusunda güncellemeler 16–18 ms çıktı. Diğer boyutlarda 1,3 ms; bu tek koşudaki sapmanın sebebi incelenmedi.
6. **Gövde dosyaları (E):**
   - Tam materyalizasyon ve gövde okuması daha hızlı.
   - Gövde güncellemesi iki kaynaklı (dosya + veritabanı) ve 2,5× yavaş.
   - İki kaynak arası tutarlılık (çökmede yetim dosya veya eksik gövde) ek kurtarma kuralı gerektirir.
