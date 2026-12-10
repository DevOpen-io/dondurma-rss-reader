# Hive büyüme analizi (Phase 4 H)

[Teknik sağlamlaştırma dizini](README.md) · Ham veri: [benchmarks/phase4/hive/](benchmarks/phase4/hive/) · Benchmark: [`tool/benchmarks/phase4_hive_growth_bench_test.dart`](../../tool/benchmarks/phase4_hive_growth_bench_test.dart)

## Bulgu

Phase 3, değişmemiş liste anlık görüntüsünün yeniden yazılmasını durdurdu. Ama liste **gerçekten değiştiğinde** her yazım `feeds.hive`'ın sonuna eklenmeye devam ediyordu:

- Hive her `put`'u dosyanın sonuna ekler. Kutuyu ancak 60'tan fazla değer üzerine yazıldığında (ve en az %15'i silinmişse) sıkıştırır.
- Soğuk açılış dosyanın tamamını okur.
- Anlık görüntü (`cachedItemsJson`) bu kutunun en büyük değeri.

## Yöntem

- 100 yenileme döngüsü. Her döngüde 1.000 makalelik listenin ~%10'u yeni (gerçek değişiklik).
- Uygulamanın küçük anahtarları da yazılıyor (`feedErrors`, `readItemRefs`).
- Anlık görüntü 4,7 MB.
- Ölçülenler:
  - Her döngüden sonra dosya boyutu.
  - Sürecin diske yazdığı bayt (`/proc/self/io` `write_bytes`).
  - Çalıştırma sonunda kutuyu açıp anlık görüntüyü okuma süresi.
  - Döngü başına yazımların UI isolate'indeki en uzun durması.
- Ortam: host JIT, bu makine; tek koşu.

## Sonuçlar

| Seçenek | En büyük | Son | Diske yazılan (anlık görüntü × döngü'ye oranı) | Açılış + okuma | Döngü UI donması medyan / p95 / max |
|---|---:|---:|---:|---:|---:|
| Hive, varsayılan sıkıştırma (önceki kod) | 78,8 MB (16,7×) | 39,4 MB | 522 MB (1,11×) | 203 ms | 24,4 / 25,9 / 33,5 ms |
| Hive + 3×'te açık sıkıştırma | 9,9 MB (2,1×) | 9,9 MB | 734 MB (1,56×) | 62 ms | 24,1 / 25,9 / 29,5 ms |
| Ayrı, atomik değiştirilen dosya (seçilen) | 5,0 MB (1,1×) | 4,9 MB | 504 MB (1,07×) | 23 ms | 10,7 / 11,4 / 13,5 ms |
- **Önceki kod:** Dosya 100 döngüde **78,8 MB'a (anlık görüntünün 16,7 katı)** çıktı; açılış ve okuma 203 ms sürdü.
- **Açık sıkıştırma (3× eşiği):** Dosyayı 2,1× ile sınırlıyor, ama her iki-üç değişiklikte bir tüm kutuyu yeniden yazıyor. Yazılan bayt %56 artıyor.
- **Ayrı dosya:** Diskte tek kopya (1,05×), yazım 1,07×, açılış 23 ms. Hive'ın UI isolate'indeki kodlama işi de kalkıyor; döngü başına donma 24 → 10,7 ms.

## Karar ve uygulama

Anlık görüntü `feeds.hive.list-snapshot.json` dosyasına taşındı; geçici dosya + `flush` + `rename` ile atomik değiştiriliyor. Kod: [`feed_cache_policy.dart`](../../lib/services/feed_cache_policy.dart) (`readListSnapshot`, `putListSnapshot`, `clearListSnapshot`).

- **Okuma:** Önce dosya, yoksa eski Hive anahtarı. Eski kurulumlar ilk açılışta listelerini kaybetmez.
- **Taşıma:** İlk yazım, Hive'daki eski değeri siler.
- **Değişmemiş liste:** Yeniden yazılmaz (Phase 3 davranışı korundu).
- **Temizleme:** Önbelleği temizleme ve fabrika sıfırlaması dosyayı ve eski anahtarı siler.
- **Web:** Dosya sistemi olmadığı için Hive anahtarı kullanılmaya devam ediyor.
- **Kapsam dışı:** Diğer Hive ayarları taşınmadı. Açılışta ya da her yenilemede sıkıştırma yapılmıyor.

**Dayanıklılık:** Anlık görüntü bir önbellek: yeniden çekilebilir ve dizin girdisi fsync'lenmiyor. Okuyucu ya eski ya yeni dosyayı görür, yarımını görmez. Ön plan ve arka plan yazıcıları aynı anda yazmaz; bunu `StorageOwner` sağlıyor.

**Testler:** [`test/feed_snapshot_write_test.dart`](../../test/feed_snapshot_write_test.dart) (6). Kapsadıkları:
- Ayrı dosyada tutulma.
- Değişmemiş listenin yeniden yazılmaması.
- 30 gerçek değişiklikte `feeds.hive`'ın büyümemesi.
- Eski anahtarın okunup taşınması.
- İşaretin yazılması.
- Temizleme.

Anlık görüntüyü Hive anahtarından okuyan dokuz test dosyası `readListSnapshot`'a geçirildi. Yazım sayan tek test, Hive `watch` yerine bir test sayacı kullanıyor. Doğrulamalar gevşetilmedi.

## Ölçülmeyenler

- Telefonda açılış etkisi.
- Arka plan görevinin yazdığı anlık görüntünün çok-isolate süresi.
