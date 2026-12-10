# Storage analizi

[Teknik sağlamlaştırma dizini](README.md) · [Çevrimdışı depolama](../development/offline-storage.md) · [Ham denetim](appendix/storage-backup-sync-raw.md)

## Maliyet modeli (koddan doğrulandı)

- `ArticleRecordStore` tüm kalıcı makale kayıtlarını (gövdeler dahil) **tek bir JSON dosyasında** tutar. Her `mutate`: sidecar kilidi al → dosyanın tamamını oku → (metin aynıysa önbellekten, değilse) `jsonDecode` → üst düzey map'leri kopyala → `jsonEncode` → geçici dosyaya `flush: true` ile yaz → atomik `rename`. Hepsi UI isolate'inde; store içinde `compute` yok.
- Değişiklik üretmeyen bir `mutate` yazmaz ama yine kilit alır ve dosyanın tamamını okur.
- Kilit zaman aşımı 2 s (fail-closed: `StoreWriteResult.failed`); bayat kilit eşiği 2 dk.
- `FeedProvider`'ın liste anlık görüntüsü (`cachedItemsJson`) Hive'da tek string; encode/decode `compute` ile yapılır.
- Gerçek ölçek: geçici önbellek `offlineCacheLimit` ile 0–300 kayıt; yer imleri sınırsız ama tipik olarak yüzler. Tombstone'lar hiç silinmez (`deleteRecord` çağıranı yok), dosya zamanla büyür.

## Ölçümler (host VM, JIT, 2 KiB gövde/kayıt; ham veri: [benchmarks/](benchmarks/))

Baseline (`36636e6`) medyan değerleri:

| Kayıt | State dosyası | Soğuk okuma | Sıcak okuma | Tek güncelleme | Tek ekleme | Listeleme | 20 seri güncelleme |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 0,26 MB | 0,9 ms | 0,3 ms | 2,5 ms | 3,2 ms | 2,4 ms | 67 ms |
| 1.000 | 2,6 MB | 8,8 ms | 3,6 ms | 21,3 ms | 20,3 ms | 7,5 ms | 448 ms |
| 5.000 | 12,9 MB | 56 ms | 16 ms | 101 ms | 97 ms | 42 ms | 1.964 ms |
| 10.000 | 25,8 MB | 103 ms | 29 ms | 188 ms | 182 ms | 76 ms | 3.559 ms |
| 25.000 | 64,7 MB | 225 ms | 62 ms | 412 ms | 399 ms | 176 ms | 7.795 ms |

Her mutasyon dosya boyutuyla doğrusal. Gerçek çıkarılmış gövdeler 2 KiB'tan büyüktür (sıklıkla 10–30 KiB), dolayısıyla aynı kayıt sayısında dosya ve gecikme daha büyük olur.

100.000 kayıt stres testi çalıştırılmadı: 25.000 kayıtta (64,7 MB) bir güncelleme 412 ms; 100.000'de ~260 MB JSON'un her mutasyonda yeniden yazılması doğrusal olarak ~1,6 s/mutasyon ve GB düzeyinde geçici bellek demektir. Bu tahmin ölçüm değildir; ölçülen eğilim tabloda.

## Yapılan iyileştirme (TH-009)

`ArticleCleanupService.sweep` kayıt başına ayrı kilitli `mutate` çalıştırıyordu; her cache kaydından sonra tetiklenir. `ArticleRecordStore.mutateMany` aynı sözleşmeyi tek kritik bölgede uygular (tek okuma, en fazla tek yazım, epoch çiti ve hata tüm parti için). Sahiplik kilit içinde yeniden doğrulanmaya devam ediyor; yarış testi (`s5_cleanup_lifecycle_test` — *conditional tombstone*) yeni yolu da sınıyor.

| Ölçüm (1.000 kayıt, değişiklik yok) | Önce | Sonra |
|---|---:|---:|
| `cleanup.sweep_noop` medyan | 3.709 ms | 37 ms |

Kesin önce/sonra tablosu: [PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md).

## Kalan darboğazlar (DEFERRED)

1. **Mutasyon başına tüm dosyanın yeniden yazılması** (TH-020). Kayıt hazırlığında gövde için bir, her görsel için bir yazım daha; reconcile her üye için `registerArticle` (okuma + mutate).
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
