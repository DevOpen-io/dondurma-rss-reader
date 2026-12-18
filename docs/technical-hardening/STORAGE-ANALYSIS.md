# Storage analizi

[Teknik sağlamlaştırma dizini](README.md) · [Çevrimdışı depolama](../development/offline-storage.md) · [Ham denetim](appendix/storage-backup-sync-raw.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

## Maliyet modeli (koddan doğrulandı)

- `ArticleRecordStore` tüm kalıcı makale kayıtlarını (gövdeler dahil) **tek bir JSON dosyasında** tutar. Her `mutate`: sidecar kilidi al → dosyanın tamamını oku → (metin aynıysa önbellekten, değilse) `jsonDecode` → üst düzey map'leri kopyala → `jsonEncode` → geçici dosyaya `flush: true` ile yaz → atomik `rename`. Hepsi UI isolate'inde; store içinde `compute` yok.
- Değişiklik üretmeyen bir `mutate` yazmaz ama yine kilit alır ve dosyanın tamamını okur.
- Kilit zaman aşımı 2 s (fail-closed: `StoreWriteResult.failed`); bayat kilit eşiği 2 dk.
- `FeedProvider`'ın liste anlık görüntüsü (`cachedItemsJson`) Hive'da tek string; encode/decode `compute` ile yapılır.
- Gerçek ölçek: geçici önbellek `offlineCacheLimit` ile 0–300 kayıt; yer imleri sınırsız ama tipik olarak yüzler. Tombstone'lar hiç silinmez (`deleteRecord` çağıranı yok), dosya zamanla büyür.

## Ölçümler (host VM, JIT, 2 KiB gövde/kayıt; ham veri: [benchmarks/](benchmarks/))

Baseline (`36636e6`) medyan değerleri, [benchmarks/baseline.json](benchmarks/baseline.json):

| Kayıt | State dosyası | Soğuk okuma | Sıcak okuma | Tek güncelleme | Tek ekleme | Listeleme | 20 seri güncelleme |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 0,3 MB | 1,0 ms | 0,4 ms | 2,4 ms | 2,7 ms | 2,1 ms | 56,9 ms |
| 1.000 | 2,6 MB | 7,3 ms | 2,6 ms | 17,8 ms | 19,0 ms | 6,6 ms | 367 ms |
| 5.000 | 12,9 MB | 42,1 ms | 9,7 ms | 76,0 ms | 75,7 ms | 29,5 ms | 1.625 ms |
| 10.000 | 25,8 MB | 85,8 ms | 20,2 ms | 151 ms | 151 ms | 69,3 ms | 3.013 ms |
| 25.000 | 64,7 MB | 205 ms | 56,6 ms | 433 ms | 443 ms | 176 ms | 8.776 ms |

Koşular arası gürültü ±%7–19 ([PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md)). Her mutasyon dosya boyutuyla doğrusal. Gerçek çıkarılmış gövdeler 2 KiB'tan büyüktür (sıklıkla 10–30 KiB), dolayısıyla aynı kayıt sayısında dosya ve gecikme daha büyük olur.

100.000 kayıt stres testi çalıştırılmadı: 25.000 kayıtta (64,7 MB) bir güncelleme 433 ms; 100.000'de ~260 MB JSON'un her mutasyonda yeniden yazılması doğrusal olarak ~1,6 s/mutasyon ve GB düzeyinde geçici bellek demektir. Bu tahmin ölçüm değildir; ölçülen eğilim tabloda.

## Yapılan iyileştirme (TH-009)

`ArticleCleanupService.sweep` kayıt başına ayrı kilitli `mutate` çalıştırıyordu; her cache kaydından sonra tetiklenir. `ArticleRecordStore.mutateMany` aynı sözleşmeyi tek kritik bölgede uygular (tek okuma, en fazla tek yazım, epoch çiti ve hata tüm parti için). Sahiplik kilit içinde yeniden doğrulanmaya devam ediyor; yarış testi (`s5_cleanup_lifecycle_test` — *conditional tombstone*) yeni yolu da sınıyor.

| Ölçüm (1.000 kayıt, değişiklik yok) | Önce | Sonra |
|---|---:|---:|
| `cleanup.sweep_noop` medyan ([comparison.csv](benchmarks/comparison.csv)) | 3.481 ms | 38,4 ms |
| aynı, dönüşümlü A/B iki çift ([ab-1000/](benchmarks/ab-1000/)) | 3.683 / 4.184 ms | 37,1 / 37,8 ms |

Kesin önce/sonra tablosu: [PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md).

## Kalan darboğazlar (DEFERRED)

1. **Mutasyon başına tüm dosyanın yeniden yazılması** (TH-020). Gerçekçi gövdelerle ölçüm ve karar: [ADR-001](ADR-001-storage-body-separation.md). Kayıt hazırlığında gövde için bir, her görsel için bir yazım daha; reconcile her üye için `registerArticle` (okuma + mutate).
2. `_provenDonor` her yeni kayıtta `listRecords()` çağırıyor: B yer iminin geri yüklenmesi ~O(B·(R+S)).
3. Tombstone'lar ve tarihsiz makalelerin `seen` damgaları birikiyor.

## Alternatiflerin karşılaştırması

| Ölçüt | Hive CE + tek JSON (mevcut) | SQLite (`sqlite3`/`sqflite`) | SQLite + Drift | SQLite FTS5 | Hibrit (meta SQLite, gövde dosya) |
|---|---|---|---|---|---|
| Tekil yazım | O(dosya) | O(log n) satır | aynı | aynı | O(log n) + tek dosya |
| Transaction | dosya düzeyi atomik rename | ACID | ACID | ACID | meta ACID, gövde atomik rename |
| Tam metin arama | bellekte tarama | `LIKE` | `LIKE` | indeksli, sıralı | FTS5 meta üstünde |
| Çökme kurtarma | atomik rename (dizin fsync yok) | WAL | WAL | WAL | WAL + mevcut dosya protokolü |
| Çoklu isolate | sidecar kilit (mevcut) | WAL + busy timeout | aynı | aynı | aynı |
| Çoklu süreç | sidecar kilit | dosya kilitleri | aynı | aynı | aynı |
| Web | Hive IndexedDB | wasm (sqlite3.wasm, ek kurulum) | aynı | wasm derlemesine bağlı | karmaşık |
| İkili boyut | mevcut | +~1–1,5 MB/ABI (native lib) | + Drift runtime | FTS5 derlemeli sqlite gerekir | SQLite kadar |
| Göç riski | yok | yüksek (kimlik, epoch, tombstone, journal semantiği yeniden kurulmalı) | yüksek | yüksek | orta-yüksek |
| Bakım | mevcut, iyi test edilmiş protokoller | yeni katman | kod üretimi | — | iki sistem |

**Öneri:** Gerçek kullanım ölçeğinde (≤300 geçici + yüzlerce yer imi, ~1.000 kayıt ≈ 2,5–30 MB) mevcut tasarım çalışıyor; en pahalı somut darboğaz (sweep) bu çalışmada giderildi. Veritabanı göçü bu sprintte yapılmadı ve yapılmamalı: ArticleRef kimliği, generation/tombstone, persisted epoch, lifecycle ticket ve journaled reset semantiğinin tamamının yeniden kurulması gerekir. İlk adım olarak daha ucuz, geriye uyumlu iyileştirmeler önerilir:

1. Kayıt gövdelerini ana JSON'dan ayırıp içerik adresli dosyalara taşımak (medya dosyalarıyla aynı protokol; manifestte yalnız referans). Ana state küçük kalır, mutasyon maliyeti gövde boyutundan bağımsızlaşır. Okuyucu eski satır içi gövdeyi de okumalı (geriye uyum).
2. `registerArticle`/reconcile için de `mutateMany` kullanmak.
3. Tombstone'ları belirli bir epoch/yaş sonrası budamak (generation çitini koruyarak).

SQLite/FTS5 yalnızca tam metin arama ürün gereksinimi olursa ve (1) sonrası ölçümler yetersiz kalırsa, ayrı ve onaylı bir göç projesi olarak ele alınmalı (izole prototip + göç + geri dönüş planı).
