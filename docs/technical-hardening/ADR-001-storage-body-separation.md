# ADR-001: Makale gövdelerinin kayıt state'inden ayrılması

[Teknik sağlamlaştırma dizini](README.md) · [Storage analizi](STORAGE-ANALYSIS.md) · [Çevrimdışı depolama](../development/offline-storage.md) · Ham veri: [benchmarks/storage-scaling/](benchmarks/storage-scaling/)

- **Durum:** Yerine geçildi: [ADR-002](ADR-002-journaled-archive.md) (snapshot + append log) uygulandı. Body separation, compaction çok büyük arşivlerde ağırlaşırsa ikinci aşama olarak geçerliliğini korur.
- **Tarih:** 2026-12-10
- **Kapsam:** `ArticleRecordStore` (`.article-archive.v2.json`) kalıcı formatı.

## Bağlam

`ArticleRecordStore` tüm kayıtları, çıkarılmış makale gövdeleri dahil, **tek bir JSON dosyasında** tutar. Her mutasyon UI isolate'inde şunu yapar: sidecar kilidi al, dosyanın tamamını oku ve UTF-8 çöz, önbellekteki son metinle karşılaştır (aynıysa `jsonDecode` atlanır), üst düzey map'leri kopyala, tüm state'i `jsonEncode` et, UTF-8'e çevir, geçici dosyaya `flush: true` ile yaz, `rename` et (`lib/services/observed_article_persistence_io.dart`). Lock-free okumalar da dosyanın tamamını okuyup çözer; başka bir isolate'in yazdığını görmenin tek yolu budur.

Önceki ölçüm ([STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md)) 2 KiB'lık yapay gövdeler kullanıyordu. Gerçek çıkarılmış gövdeler daha büyüktür. Bu ADR'nin ölçümleri gerçekçi bir dağılım kullanır ve gövdeleri ayrı dosyalara taşıyan izole bir prototiple karşılaştırır.

## Yöntem

- Benchmark: [`tool/benchmarks/storage_scaling_bench_test.dart`](../../tool/benchmarks/storage_scaling_bench_test.dart), koşturucu [`tool/benchmarks/run_storage_scaling.sh`](../../tool/benchmarks/run_storage_scaling.sh). Her (varyant, boyut) ayrı süreçte koşar; `maxRss` o koşuya aittir.
- Prototip: [`tool/benchmarks/prototypes/body_separated_record_store.dart`](../../tool/benchmarks/prototypes/body_separated_record_store.dart). Uygulamaya bağlı değil.
- Gövde boyutu: log-normal, medyan 16 KiB, σ 0,6, [4 KiB, 64 KiB] aralığına kırpılmış (UTF-16 kod birimi). Gerçekleşen: medyan ~16,2 K, ortalama ~19,4 K, p95 ~42 K. İçerik HTML'dir (paragraf, başlık, tırnaklı `href`). Çift numaralı kayıtlar Türkçedir (ASCII dışı karakter), dolayısıyla bellekte iki baytlık string olurlar. Her gövde benzersizdir; içerik adreslemesi dedup avantajı almaz.
- Veri setleri iki varyantta bayt bayt aynıdır, deterministik üretilir ve doğrudan dosyaya yazılır (API üzerinden seed edilmez). Ölçümden önce iki varyant da aynı kaydı ve gövdeyi döndürdüğünü doğrular.
- Ortam: Flutter 3.50.2 / Dart 3.14.2, `flutter test` host VM, **JIT**. Bench dizini `.dart_tool/storage_bench`, btrfs `compress=zstd:1`, NVMe. `/tmp` bilerek kullanılmadı: tmpfs'te `flush` bedavadır. Sayılar tasarım karşılaştırması içindir. Release/AOT cihaz performansı değildir.
- Her JSON tüm ham örnekleri (`samples_us`), medyan/p95/Q1/Q3/IQR'ı, ölçüm serisinin önünde ve arkasında `currentRss`'i ve `maxRss`'i içerir. Örnek sayısı boyutla azalır: ≤1k'da 20 (ağır işlemlerde 10), 5k'da 10/5, 10k'da 5/3, ≥25k'da 3/2. Isınma koşuları ayrıdır.

Ölçülen işlemler: `update_meta` (tek kayıtta yalnız `attempts` değişir; sahiplik/retry/medya durumu değişiklikleri bu sınıftadır), `update_body` (gövde aynı boyutta yeni bir metinle değişir), `batch_meta_x20` (**tek** `mutateMany` çağrısıyla 20 kayıt), `warm_read` / `cold_read` (gövdeyle birlikte tek kayıt; cold her seferinde yeni store instance'ıdır), `list` (current: `listRecords`; prototip: yalnız metadata ve gövdelerle birlikte), ayrıca senkron codec adımları dosya metni üzerinde tek tek ölçüldü.

## Ölçümler

Medyan ms (host VM, JIT). "Yazılan bayt" bir mutasyonun diske yazdığı veridir (write amplification). Current'ta bu tüm dosyadır. Prototipte index'e gövde değiştiyse yeni gövde dosyası eklenir.

| Kayıt | State / index dosyası | Tek güncelleme (meta) | Tek güncelleme (gövde) | mutateMany ×20 | Sıcak okuma | Soğuk okuma | Listeleme | maxRss |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 100 | 1,95 MB / 0,064 MB | 41,1 / **8,5** | 43,2 / **11,2** | 47,7 / **17,0** | 13,4 / **1,0** | 17,3 / **2,1** | 12,7 / **2,2** (gövdeli 24,2) | 221 / 166 MiB |
| 1.000 | 21,1 MB / 0,65 MB | 247,9 / **13,1** | 239,5 / **15,5** | 235,9 / **16,5** | 131,2 / **2,8** | 216,6 / **7,1** | 81,8 / **7,6** (gövdeli 155,2) | 662 / 216 MiB |
| 5.000 | 105,4 MB / 3,27 MB | 1.031 / **65,8** | 1.033 / **64,3** | 1.045 / **74,7** | 348,9 / **7,7** | 719,5 / **49,8** | 386,5 / **56,1** (gövdeli 1.347) | 2.144 / 390 MiB |
| 10.000 | 214,0 MB / 6,55 MB | 2.367 / **57,3** | 2.384 / **66,5** | 2.395 / **67,7** | 830,4 / **7,5** | 1.493 / **50,9** | 1.101 / **57,4** (gövdeli 1.471) | 3.738 / 681 MiB |
| 25.000 | 537,0 MB / 16,5 MB | 6.229 / **138,9** | 6.248 / **150,9** | 6.304 / **146,4** | 3.290 / **14,2** | 3.559 / **130,7** | 2.128 / **156,7** (gövdeli 3.645) | 8.841 / 1.383 MiB |
| 50.000 | atlandı / 33,0 MB | — / **280,9** | — / **275,3** | — / **279,1** | — / **25,9** | — / **234,6** | — / **285,5** (gövdeli atlandı) | — / 1.060 MiB |
| 100.000 | atlandı / 66,2 MB | — / **608,1** | — / **640,8** | — / **857,5** | — / **86,1** | — / **586,3** | — / **772,9** (gövdeli atlandı) | — / 1.839 MiB |

Hücre biçimi: `current / prototip`. Prototipte gövde dosyalarının toplamı current state dosyasıyla aynı mertebededir (10k: 207 MB, 10.000 dosya; 100k: 2,09 GB, 100.000 dosya).

Yazılan bayt / mutasyon: current'ta = state dosyası (10k'da 214 MB). Prototipte meta güncellemesi = index (10k'da 6,5 MB). Gövde güncellemesi = index + gövde (10k'da 6,6 MB). Fark tüm boyutlarda ~30×'tur.

**Senkron, UI isolate'ini bloklayan codec maliyeti**, dosya metni üzerinde ayrı ayrı ölçüldü (medyan ms):

| Kayıt | UTF-8 çözme (her okuma) | `jsonDecode` (metin değiştiğinde) | `jsonEncode` (her yazım) | UTF-8 kodlama (her yazım) |
|---:|---:|---:|---:|---:|
| 1.000 current / proto | 61,5 / 0,2 | 74,8 / 3,7 | 85,8 / 3,0 | 50,8 / 1,4 |
| 10.000 current / proto | 997,8 / 1,8 | 1.184,9 / 54,6 | 1.386,4 / 36,4 | 616,6 / 11,8 |
| 25.000 current / proto | 1.688,4 / 3,4 | 1.968,6 / 100,4 | 2.100,0 / 77,7 | 1.168,6 / 26,2 |
| 100.000 proto | 22,7 | 757,7 | 425,5 | 244,2 |

Bir current mutasyonu, okuma için UTF-8 çözmeyi, yazım için `jsonEncode`'u ve UTF-8 kodlamayı aynı isolate'te senkron olarak öder. 1.000 gerçekçi kayıtta bu ~200 ms'dir, yani 60 Hz'de ~12 kare. Bir okuma bile (yalnız `read`) dosyanın tamamını UTF-8 çözer.

RSS notları: `maxRss` süreç boyu tepedir. Current'ta tepeyi büyük ölçüde izole codec ölçümü belirler, çünkü bayt + metin + çözülmüş state + kodlanmış metin aynı anda tutulur. Store işlemleri sırasındaki tepe (işlem başına `max_rss`) daha düşüktür: current 10k'da ~1,7 GB, 25k'da 6,1 GB. Prototipte 10k'da ~0,28 GB. Her iki değer de JSON'da var. Prototipin maxRss'i monoton değildir (25k: 1.383 MiB, 50k: 1.060 MiB), çünkü 25k koşusu tüm gövdeleri bellekte tutan gövdeli listelemeyi içerir; 50k ve üstünde bu ölçüm atlandı.

Atlananlar (gerekçe JSON'da `skipped` alanında): current varyantı 50k ve 100k'da koşulmadı. 5k, 10k ve 25k da ~2 GB sınırının üstündeydi ama ölçüldü; 25k yalnız karşılaştırma için `BENCH_FORCE_CURRENT=1` ile bir kez koşuldu (537 MB dosya, store işlemlerinde 6,1 GB tepe, codec ölçümüyle 8,8 GB maxRss, 2,5 dk). 50k için **tahmin, ölçüm değil** (25k'dan doğrusal): ~1,07 GB dosya, store işlemlerinde ~12 GB tepe ve ~12,5 s/mutasyon. Bu, ölçüm makinesinin boştaki belleğine (~15 GB, swap zaten kullanımda) dayandığı için koşulmadı; 100k bunun iki katıdır. Prototipte gövdeli listeleme 50k ve üstünde atlandı: tüm gövdeler aynı anda bellekte (~2 bayt × 19 K × n) 2 GB'ı aşar.

## Gürültü

Prototipin 1k/5k/10k ölçümleri iki kez daha koşuldu ([repeats/run2](benchmarks/storage-scaling/repeats/run2/), [repeats/run3](benchmarks/storage-scaling/repeats/run3/)). Tek güncelleme (meta) medyanları üç koşuda: 1k 13,1 / 15,6 / 10,9 ms; 5k 65,8 / 50,5 / 33,8 ms; 10k 57,3 / 62,7 / 71,6 ms. Yani koşular arası sapma ±%30'a kadar çıkıyor ve sıralamayı tek koşudan okumak yanıltıcı. Current için duman testi ile asıl koşu 1k'da %10 farklıydı (226 / 248 ms). Current ile prototip arasındaki fark (1k'da ~19×, 10k'da ~40×) bu gürültünün çok üstündedir. Tablo ilk koşuyu gösterir.

## Bulgular

1. Current store'da her mutasyonun maliyeti state dosyasıyla doğrusaldır ve dosyanın ~%97'si gövdedir. Gerçekçi gövdelerle 1.000 kayıt 21 MB'tır ve tek alanlık bir güncelleme 248 ms sürer. Bu süre UI isolate'indedir.
2. Body separation sabiti küçültür, karmaşıklığı değiştirmez. Index hâlâ her mutasyonda bütünüyle yeniden yazılır. 1.000 kayıtta güncelleme 13 ms, 10.000'de 57 ms, 100.000'de 608 ms'dir. Index kayıt başına ~660 bayt büyür. 5k ile 10k'nın ilk koşuda neredeyse aynı çıkması (65,8 / 57,3 ms) gürültüdür; tekrarlarda 5k 50,5 / 33,8 ms, 10k 62,7 / 71,6 ms ölçüldü (aşağıda Gürültü).
3. Okumalar gövde boyutundan bağımsızlaşır: sıcak okuma 1.000'de 131 ms'den 2,8 ms'ye iner, 10.000'de 830 ms'den 7,5 ms'ye.
4. Gerileme: tüm gövdeleri birlikte listelemek prototipte daha yavaştır (1.000'de 82 ms'ye karşı 155 ms, 10.000'de 1,10 s'ye karşı 1,47 s, 25.000'de 2,13 s'ye karşı 3,65 s), çünkü her gövde ayrı bir dosya okumasıdır. Bugünkü `listRecords`/`listRecordsForGc` çağıranları gövdeye ihtiyaç duymaz ya da tek bir kayıt için duyar:
   - `TempCacheMembership` ve cleanup sweep gövdeyi kullanmaz.
   - `listArticleStatuses` (`ArticleStatus.fromRecord`) yalnız gövdenin boş olup olmadığını sorar; bunun için `bodyLength` metadata'da tutulabilir.
   - `_provenDonor` gövdeyi yalnız bulunan tek donör için ister (`donor.body`).
   - `_preparePending` → `_prepareRecord` gövdeyi yalnız işi vadesi gelmiş kayıt için, çıkarılan metnin RSS gövdesinden fazla olup olmadığını karşılaştırırken ister (`plainText(record.body ?? '')`).
   - "Yalnız özet saklandı" durumu (`bodySource == 'rss'` ve görünür metin < 1.000 karakter) tek kayıt okumasıyla `ArticlePageProvider`'da hesaplanır; listeleme yolunda değil. `LegacyArchiveScreen` gövdeyi yalnız açılan karantina kaydı için gösterir.
   
   Dolayısıyla metadata listesi yeterlidir ve gövdeler tembel yüklenebilir.
5. `mutateMany` batch'i current'ta tek mutasyonla aynı maliyettedir (tek yazım). TH-009'un kazancı burada da geçerli.

## Seçenekler

| Seçenek | Artı | Eksi |
|---|---|---|
| **A. Statüko** (tek JSON, gövdeler içinde) | Kod değişmez, göç riski yok. Protokoller (kilit, epoch, tombstone, journaled reset) iyi test edilmiş. ≤300 geçici + az sayıda yer iminde çalışır. | Gerçekçi gövdelerle 1k kayıtta 248 ms/mutasyon ve 131 ms/okuma, tamamı UI isolate'inde. 5k'da 1 s, 10k'da 2,4 s. Yer imleri sınırsız, tombstone'lar budanmıyor, dolayısıyla dosya zamanla büyür. Okuma bile dosyanın tamamını çözer. |
| **B. Body separation** (metadata JSON index + içerik adresli gövde dosyaları) | Tek güncellemede 1k–10k arası ölçülen ~19–41× hız (100 kayıtta ~5×) ve ~30× daha az yazım. Mevcut kilit/atomik rename/epoch/tombstone/ArticleRef semantiği aynen kalır. Medya havuzundaki protokol (içerik dosyası + referans + GC) zaten var. Yeni bağımlılık yok. Göç kademelidir ve geriye uyumludur. | Index hâlâ O(n) yeniden yazılır (100k'da 0,6 s). Gövde dosyaları için GC, reset ve sağlam bir digest gerekir. Tüm gövdeleri tarayan bir işlem yavaşlar. Web (Hive stub) yolu ayrı ele alınmalıdır. |
| **C. Kayıt başına dosya** (her kayıt kendi JSON'u) | Mutasyon O(1) olur. Index rewrite yok. | Listeleme n dosya okuması demektir: B'nin ölçülen gövdeli listelemesi 10k'da 1,47 s; C'de metadata listesi de dosya başına okuma olacağından buna yaklaşması beklenir (tahmin, ölçülmedi). Kilit ve epoch/journal kayıt başına ya da global kilit+dizin olarak yeniden tasarlanmalıdır. `seen`/`quarantine`/epoch için yine merkezi bir dosya gerekir. Çökme anında kısmi çoklu-kayıt batch'leri (`mutateMany`'nin hepsi-ya-hiç sözleşmesi) bozulur. |
| **D. SQLite / Drift** | Satır başına O(log n) yazım, ACID, WAL, sorgu, isolate'ler arası busy-timeout. | Native kütüphane (+~1–1,5 MB/ABI). Web için wasm kurulumu gerekir. Drift kod üretimi ister. Kimlik, generation/tombstone, epoch, LifecycleGate ticket ve journaled reset semantiğinin tamamı yeniden kurulmalıdır. Yüksek göç riski. Yeni bağımlılık onayı gerekir. |
| **E. SQLite FTS5** (arama için) | İndeksli tam metin araması ve sıralama. | Bugün ürün gereksinimi değil: arama bellekteki liste üzerinde ve 50k öğede ~160 ms ([PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md)). FTS5'li sqlite derlemesi gerekir. D'nin tüm maliyeti artı indeks bakımı. |

## Karar

**B (body separation) hedef tasarım olarak önerilir.** Bu fazda production göçü yapılmaz. `lib/` dokunulmadı (aşağıya bakın). Gerekçe:

- Ölçülen darboğaz gövde baytlarıdır. B bunu, mevcut ve test edilmiş protokollerin hiçbirini değiştirmeden ~30× küçültür.
- D/E'nin getireceği O(log n) yazım ancak index ≫10k kayıt olduğunda fark yaratır (B'de 10k = 57 ms). Bu ölçek ürünün beklenen kullanımının (yüzlerce kayıt) çok üstündedir.
- C, `mutateMany`'nin atomikliğini ve merkezi epoch/journal modelini bozar.

SQLite/FTS5 ancak tam metin arama bir ürün gereksinimi olursa ya da B sonrası index ölçümleri (≥25k kayıtta >150 ms/mutasyon) gerçek kullanıcı ölçeğinde görülürse, ayrı ve onaylı bir proje olarak yeniden açılır.

## Sonuçlar

- Mutasyon ve okuma maliyeti gövde boyutundan bağımsızlaşır. Gerçekçi 1k kayıtta UI isolate'i bloklaması ~200 ms'den <10 ms'ye iner.
- Diskte n ek dosya oluşur (10k → 10.000 küçük dosya; 2 hex alt dizine dağıtılır). Dosya sistemi meta verisi ve yedekleme/taşıma bundan etkilenir; `AppBackup` bugün arşivi kapsamıyor, bu değişmez.
- Gövde dosyaları için yeni bir GC yükümlülüğü doğar (medya GC'sinin kardeşi).
- Gövdeyi tarayan bir gelecek özellik (örneğin tam metinde arama) dosya başına okuma öder. Bu, E'yi yeniden değerlendirme tetikleyicisidir.

## Rollout / göç planı (uygulanmadı)

1. **Okuma geriye uyumu (önce yayınlanır):** Okuyucu hem `body` (satır içi, schema 2) hem `bodyRef` (schema 3) alanını tanır. Ref'i olan ama dosyası eksik bir gövde boş değil "hazır değil" sayılır (`bodyState → pending`, yeniden hazırlanır). Bu sürüm hâlâ schema 2 yazar. Böylece geri dönüş güvenlidir.
2. **Yazım (sonraki sürüm):** Yeni dosya `.article-archive.v3.json`. v1→v2'deki desen aynen izlenir: v3 yoksa store kilidi altında v2'den bir kez türetilir. Önce tüm gövde dosyaları yazılır (temp + flush + rename), sonra v3 index atomik olarak yayınlanır. Epoch, `seen` ve `quarantine` taşınır. v2 yalnız göç girdisi olarak kalır, reset ikisini de temizler. Yarıda kalan göç yalnız yetim gövde dosyası bırakır, asılı referans bırakmaz.
3. **Yazım sırası:** Gövde dosyası her zaman index'ten önce yazılır. İçerik adresli dosya bir kez yazıldıktan sonra değişmez, bu yüzden okuyucular kilit almadan okuyabilir.
4. **Lifecycle / epoch / journal:** Gövde yayını medya gibi `LifecycleGate` ticket'ı altında yapılır. Epoch çiti index commit'inde uygulanır. Çitin reddettiği bir yazımın gövde dosyası yetim kalır ve GC'ye bırakılır. `AppResetService` journal'ına "gövde dizinini sil" adımı eklenir: önce index `wipeAll`, sonra dizin. Yarıda kalırsa başlangıçta tamamlanır.
5. **GC:** `ArticleMediaStore.unreferencedFiles` deseni kullanılır. Referans kümesi, temiz bir index anlık görüntüsündeki canlı + karantina kayıtlarının `bodyRef`'leridir. Kirli anlık görüntüde (#40) hiçbir şey silinmez. Koruma süresi uygulanır; son kararda silme kilit + ticket altında yeniden doğrulanır. İçerik adreslemesi aynı gövdeyi paylaşan kayıtları (donör kopyası, çoklu feed) tek dosyaya indirir. Referans sayımı medya havuzundaki gibi tarama ile yapılır, sayaç tutulmaz.
6. **Digest:** Prototipteki 64-bit FNV-1a + uzunluk çakışmaya dayanıklı değildir. Production'da SHA-256 kullanılmalıdır. Bunun için `crypto` doğrudan bağımlılık yapılmalıdır (bugün yalnız transitive), ki bu bir bağımlılık kararıdır. Alternatif: dedup isabetinde içerik karşılaştırması.
7. **Çoklu isolate:** Tek serileştirme noktası index kilidi olarak kalır. Background isolate'in yazdığı gövde dosyası, ancak index commit'iyle görünür hale gelir.
8. **Web:** `observed_article_persistence_stub.dart` Hive üzerinden çalışır, dosya sistemi yoktur. Web için gövdeler ayrı Hive anahtarlarında tutulabilir ya da satır içi kalabilir.
9. **Testler:** v2→v3 göçü, çökme noktaları (gövde yazıldı / index yazılmadı), eksik gövde dosyası, reset yarıda kalması, GC'nin kirli anlık görüntüde durması ve çoklu-isolate yarışı için mevcut `s2`/`s5` regresyonlarının karşılıkları yazılmalıdır.

## Riskler

- Index hâlâ O(n). Sınırsız yer imi ve budanmayan tombstone'larla 25k+ kayıtta mutasyon >130 ms olur. Tombstone budama ([STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md) madde 3) B ile birlikte değerlendirilmelidir.
- Göç sırasında disk kullanımı geçici olarak iki katına çıkar (v2 + gövde dosyaları).
- Dizin `fsync` yapılmıyor (mevcut durum). Çökmede rename kaybolabilir, gövde dosyası için de aynısı geçerli. Eksik gövdenin "hazır değil" sayılması bu riski veri kaybından yeniden indirmeye çevirir.
- Ölçümler JIT/host üzerindedir. Mobil cihazda (daha yavaş depolama ve CPU, ancak AOT) mutlak sayılar farklıdır. Oranların korunması beklenir ama doğrulanmadı.
- Prototipte GC, reset ve eşzamanlılık testleri yok. Burada ölçülen yalnız maliyettir, doğruluk değil.

## Bu fazda `lib/` değişikliği

Yapılmadı. Format değiştirmeyen adaylar incelendi:

- **`_writeState` içindeki ikinci `_copyState`:** Kaldırılabilir, ama kayıt başına yalnız bir map kopyasıdır. Ölçülen maliyetin içinde gürültü düzeyindedir.
- **Değişmeyen kayıtların JSON parçalarını önbellekleyip bayt bayt aynı çıktıyı kurmak:** `jsonEncode`'un payını (1k'da ~86 ms) azaltır. Ancak tüm dosya kadar ek bellek tutar ve encode ile okuma tarafındaki UTF-8 maliyetleri yine kalır.
- **Okumada stat (boyut/mtime) ile değişiklik tespiti:** Aynı boyut ve mtime'a sahip başka bir isolate yazımını kaçırabilir. Güvenli değildir.

Hiçbiri semantiği koruyarak darboğazı (dosya boyutu) değiştirmiyor. Bu yüzden B'nin yerine geçmezler.
