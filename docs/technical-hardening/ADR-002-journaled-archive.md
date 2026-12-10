# ADR-002: Makale arşivi için snapshot + append log (journal)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-001](ADR-001-storage-body-separation.md) · [Maksimum performans](MAX-PERFORMANCE.md) · [Çevrimdışı depolama](../development/offline-storage.md) · Ham veri: [benchmarks/journal/](benchmarks/journal/)

- **Durum:** Kabul edildi ve uygulandı. ADR-001'deki B seçeneğinin (body separation) yerine geçer.
- **Tarih:** 2026-12-10
- **Kapsam:** `ArticleRecordStore` kalıcı formatı ve kilidi. Yeni bağımlılık yok, SQLite yok.

## Bağlam

[MAX-PERFORMANCE.md](MAX-PERFORMANCE.md) tek kayıt değişikliğinin tabanını ölçtü: bu diskte bir `fsync` ~1 ms. Eski tasarım 1.000 gerçekçi kayıtta değişiklik başına 21 MB'lık dosyanın tamamını UI isolate'inde kodlayıp yazıyordu (~215 ms).

ADR-001'in B seçeneği gövdeleri ayırıp 13 ms'ye iniyordu, ama tabana yaklaşamıyordu. Ölçülen iki engel:

1. Index her değişiklikte yine bütünüyle yeniden yazılıyor (1k'da ~12 ms).
2. Lock-file protokolü tek başına 2,15 ms tutuyor: guard dizini, iki ayrı `flush: true` yazım. Yalnız kilit, tabanın iki katı.

## Karar

1. **Snapshot + append log.**
   - `.article-archive.v3.json` bir snapshot'tır. İlk üyesi `gen`, gövdesi schema 2 ile aynı.
   - `.article-archive.v3.json.log` bir append log'dur. Bir mutasyon yalnız kendi delta'sını tek bir frame olarak ekler ve `flush` eder.
   - Frame biçimi: 4 bayt uzunluk + 4 bayt FNV-1a-32 + UTF-8 JSON delta.
   - Log'un ilk frame'i `{"gen": G}` başlığıdır. Log yalnız aynı generation'daki snapshot'a uygulanır.
2. **Kernel kilidi.** `KernelLockedArchivePersistence`, mevcut native `flock`/`LockFileEx` bağlamasını (`LifecycleMutexBindings`) `.flock` dosyası üzerinde kullanır.
   - Kilidi almak hiçbir şey yazmaz.
   - Sahibi ölünce kilidi kernel bırakır, bu yüzden stale-lock kurtarması gerekmez.
   - Aynı instance'ın çağıranları önce bellekte sıraya girer.
   - Zaman aşımı sözleşmesi (`failed`) aynıdır.
3. **Artımlı okuma.** Decode edilmiş state bellekte tutulur. Her erişim snapshot'ın ilk baytlarındaki generation'ı ve log'un görülmemiş kuyruğunu okur.
   - Okuyucular kilitsizdir.
   - Bir log son ekini sırayla yeniden oynatmak idempotent olduğundan, aynı isolate'teki yazarla yarışmaları güvenlidir.
4. **Compaction.** Log, snapshot boyutunu (en az 1 MiB) geçince yeni generation'da önce snapshot, sonra boş log yayımlanır.
   - 256 KiB'tan büyük arşivlerde yükleme ve compaction yardımcı isolate'te yapılır (`Isolate.run`).
5. **Migration.** v3 yokken kilit altında bir kez yapılır. Önce v2 okunur (aynı biçim), v2 yoksa v1 migration'ı eskisi gibi çalışır. v2 ve v1 dosyalarına dokunulmaz. `wipeAll` v3, v2 ve v1'in hepsini temizler.
6. **Web.** Hive store'unda log yoktur. Her mutasyon eskisi gibi tüm state'i yazar ("snapshot mode"). Aynı mod, journal arayüzünü uygulamayan test çiftlerinde de çalışır.

## Doğruluk değişmezleri ve testleri

Hepsi [`test/article_archive_journal_test.dart`](../../test/article_archive_journal_test.dart) içinde (17 test). Mevcut tüm depolama testleri ek olarak journal modunda koşar, çünkü `FileObservedArticlePersistence` artık journal'ı uygular.

| Değişmez | Test | Bozunca kırılıyor mu |
|---|---|---|
| Yarıda kalmış ekleme (eksik frame) okuyucuya görünmez; sonraki yazar keser | `an interrupted append is ignored…` | Evet: kesme kaldırılınca kırmızı |
| Checksum'ı tutmayan son frame yarım sayılır | `a final frame failing its checksum…` | Evet |
| Arkasından bayt gelen bozuk frame fail closed'dur; dosyalar değişmez | `a corrupt frame with more frames after it…` | — |
| Başarısız ekleme geri kesilir, iz bırakmaz | `a failed append is rolled back…` | — |
| Snapshot ile log arasındaki compaction çökmesi veri kaybettirmez; eski generation'da önbelleği olan yazar yeni snapshot'ı görüp eklemeden önce yeniden yükler | `a crash between snapshot and log loses nothing` | Evet: generation kontrolü kaldırılınca kırmızı |
| `mutateMany` tek frame'dir; sonraki ref öncekinin sonucunu görür | `mutateMany is one frame…` | — |
| v2 migration'ı bir kez yapılır, v2'ye dokunulmaz; okunamayan v2 fail closed'dur | migration testleri | — |
| `wipeAll` journal'ı ve tüm eski arşivleri boşaltır, epoch çitini korur | `wipeAll empties…` | — |
| Kernel kilidi tutulurken yazım `failed` olur, okuma bloklanmaz; kilit dosyası silinmez | kernel lock testleri | — |
| Başka bir isolate'teki yazarlarla aynı anda 60 yazım kayıpsızdır | `writers in another isolate…` | — |

Test çiftleri (`_BeforeLock`, `_BeforeWrite`, `_FailingWrites`), ortak [`test/support/delegating_journal.dart`](../../test/support/delegating_journal.dart) mixin'iyle journal'ı iletir. Böylece yarış testleri üretimdeki modda koşar. `_BeforeWrite` ve `_FailingWrites` hem `write`'ta hem `appendLog`'da durur ya da hata verir; anlamları değişmedi.

## Ölçümler

**Ortam:**

- Host VM, JIT (`flutter test`), i7-13650HX.
- btrfs (`compress=zstd:1`), NVMe.
- 3 tam tur. Eski tasarım (`f02d305`) ile journal sırayla, aynı veri setiyle, aynı benchmark koşturucusunda ölçüldü.
- Gerçekçi gövdeler (medyan 16 KiB), [ADR-001](ADR-001-storage-body-separation.md) veri seti.

**"UI donması" ölçümü:** işlem sırasında 1 ms'lik bir timer'ın çalışamadığı en uzun aralık. Bu, işlemin çağıran isolate'e koyduğu senkron iştir; UI isolate'inde ekranın donduğu süreye karşılık gelir. Timer aralığı yüzünden alt sınırı ~1–2 ms'dir.

Hücreler: 3 turun medyanlarının ortancası.

| İşlem | Kayıt | Eski: süre | Eski: UI donması | Journal: süre | Journal: UI donması | Hızlanma (süre) |
|---|---:|---:|---:|---:|---:|---:|
| Tek kayıt, meta güncelleme | 1.000 | 215,9 ms | 153,1 ms | **1,75 ms** | **2,1 ms** | 123× |
| Tek kayıt, gövde güncelleme | 1.000 | 214,3 ms | 149,9 ms | **1,95 ms** | **2,0 ms** | 110× |
| `mutateMany` ×20 | 1.000 | 219,3 ms | 150,8 ms | **5,9 ms** | **4,8 ms** | 37× |
| Sıcak okuma | 1.000 | 74,9 ms | 68,8 ms | **0,27 ms** | **0,5 ms** | 277× |
| Listeleme | 1.000 | 76,2 ms | 79,4 ms | **4,6 ms** | 12,4 ms | 17× |
| Soğuk okuma (ilk yükleme) | 1.000 | 138,0 ms | 133,9 ms | 143,1 ms | **6,7 ms** | 1× (süre), 20× (donma) |
| Tek kayıt, meta güncelleme | 10.000 | 2.369 ms | 1.581 ms | **2,36 ms** | **2,2 ms** | ~1.000× |
| Sıcak okuma | 10.000 | 824,9 ms | 729,3 ms | **0,33 ms** | **0,4 ms** | ~2.500× |
| Soğuk okuma | 10.000 | 1.408 ms | 1.343 ms | 1.489 ms | **91,7 ms** | 1× (süre), 15× (donma) |

100 ve 5.000 kayıt için tablolar JSON'larda (`run{1,2,3}/{baseline,journal}_{n}.json`). 100 kayıtta meta güncellemesi 29,9 ms'den 1,9 ms'ye, 5.000'de 1.064 ms'den 2,1 ms'ye iner.

**Amortize maliyet, compaction:** Compaction, log snapshot boyutunu geçtiğinde yapılır. 1.000 kayıtta bu ~21 MB, yani ~1.300 gövde güncellemesinde bir kez demektir. Ölçüm için her mutasyonda compaction'a zorlandı:

| Kayıt | Compaction'lı mutasyon süresi | UI donması | Kilidi tutma süresi |
|---:|---:|---:|---:|
| 100 | 34,5 ms | 3,0 ms | ≈ süre |
| 1.000 | 289,7 ms | 11,3 ms | ≈ süre |
| 5.000 | 1.440 ms | 54,0 ms | ≈ süre |
| 10.000 | 3.118 ms | 102,5 ms | ≈ süre |

Compaction yardımcı isolate'te çalışır. UI isolate'ine düşen pay, aynı isolate grubunda paylaşılan heap'in GC duraklamalarıdır.

**Bilinen sınır:** 10.000 gerçekçi kayıtta compaction kilidi ~3,1 s tutar. Bu, 2 s'lik kilit zaman aşımını geçer. O pencerede diğer isolate'in (Workmanager) bir yazımı `failed` döner ve sözleşmeye göre sonra yeniden dener; veri kaybı yoktur. Ürünün beklenen ölçeği (≤300 geçici + yer imleri) bunun çok altındadır. Ölçek büyürse ADR-001'in body separation'ı compaction'ı da küçültür, yani ikinci aşama olarak eklenebilir.

**Soğuk okuma süresi düşmedi:** İlk yükleme yine tüm snapshot'ı okur ve çözer. Yalnız UI isolate'inden çıkarıldı: 1k'da donma 134 ms'den 6,7 ms'ye indi. Kalan donma, çözülmüş state'in isolate'ler arası aktarımı (`Isolate.exit` doğrulaması) ve GC'dir.

## Tabana göre

[MAX-PERFORMANCE.md](MAX-PERFORMANCE.md) §2'deki taban, aynı diskte tek bir dayanıklı küçük yazımdı (temp + `fsync` + rename): 0,97–1,20 ms.

Journal'ın tek güncellemesi 1,75 ms'dir ve bunun ~1 ms'si `fsync`'tir. Kalan ~0,7 ms şunlardır:

- kilit dosyasının açılması
- snapshot generation'ının okunması
- log kuyruğunun okunması
- frame'in kodlanması

Bu üç dosya açma işi, başka bir isolate'in yazımını görmenin ve generation'ı doğrulamanın asgari maliyetidir; kaldırılırsa çapraz isolate tutarlılığı ve çökme güvenliği kaybolur.

## Sonuçlar

- Dosya biçimi değişti: v3 snapshot + log + `.flock`. Eski bir sürüme geri dönülürse eski sürüm v2'yi okur. Bu, migration anındaki durumdur; sonradan yapılan değişiklikleri görmez. Play/App Store sürüm düşürmeye izin vermediği için pratikte kaldırıp yeniden kurma gerekir.
- Arşiv yine ~1× veri boyutunda, artı en fazla snapshot boyutu kadar log. Disk kullanımı en kötü 2×'tir.
- Web değişmedi.

## Değişen dosyalar

- [`lib/services/archive_journal.dart`](../../lib/services/archive_journal.dart): saf format. I/O yok, web'de de derlenir.
- [`lib/services/observed_article_persistence.dart`](../../lib/services/observed_article_persistence.dart): `ArchiveJournal` arayüzü.
- [`lib/services/observed_article_persistence_io.dart`](../../lib/services/observed_article_persistence_io.dart): dosya journal'ı, `KernelLockedArchivePersistence`, `createArchivePersistence`.
- [`lib/services/article_record_store.dart`](../../lib/services/article_record_store.dart): journal ve snapshot modu. Herkese açık API aynı kaldı.
