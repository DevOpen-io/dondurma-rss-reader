# ADR-002: Makale arşivi için snapshot + append log (journal)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-001](ADR-001-storage-body-separation.md) · [Maksimum performans](MAX-PERFORMANCE.md) · [Çevrimdışı depolama](../development/offline-storage.md) · Ham veri: [benchmarks/journal/](benchmarks/journal/)

- **Durum:** Kabul edildi ve uygulandı. ADR-001'deki B seçeneğinin (body separation) yerine geçer. **Phase 3 bağımsız incelemesi ciddi bir okuyucu görünürlüğü hatası buldu ve düzeltti; okuma, sonuç ve bakım davranışı değişti:** [PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md). Depolama mimarisi o raporda READY işaretlenmedi.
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
   - ~~Okuyucular kilitsizdir.~~ **Phase 3'te değişti:** okuyucular dosyaları paylaşımlı (reader) kernel kilidi altında okur. Kilitsiz okuma, flush'ı sonradan başarısız olup geri alınan bir frame'i gösterebiliyor ve onaylanmış yazımların kaybına yol açabiliyordu. Ayrıntı: [PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md) §B.
   - Önbelleği olan okuyucu beklemez: kilit meşgulse en son yakaladığı commit'li görüntüyü döner. Önbelleği olmayan okuyucu yazarı bekler.
   - Yazar önceliği: yazar `.flock.gate` kapısını tutarken bekler; yeni okuyucular içeri girmez.
   - Aynı isolate'teki yazarla yarışma, offset ve generation kontrolüyle güvenlidir: okuyucu, beklediği yerden ilerlemediyse uygulamaz ve yeniden dener. Uygulanamayan bir frame (ör. silinmiş bir kaydın yaması) tam yeniden yüklemeye düşer.
   - 64 KiB'tan uzun görülmemiş kuyruk yardımcı isolate'te tek bir delta'ya katlanır ve tek adımda uygulanır (Phase 3 §C).
4. **Compaction.** Log, snapshot boyutunu (en az 1 MiB) geçince yeni generation'da önce snapshot, sonra boş log yayımlanır.
   - 256 KiB'tan büyük arşivlerde yükleme ve compaction yardımcı isolate'te yapılır (`Isolate.run`).
5. **Migration.** v3 yokken kilit altında bir kez yapılır. Önce v2 okunur (aynı biçim), v2 yoksa v1 migration'ı eskisi gibi çalışır. v2 ve v1 dosyalarına dokunulmaz. `wipeAll` v3, v2 ve v1'in hepsini temizler.
6. **Web.** Hive store'unda log yoktur. Her mutasyon eskisi gibi tüm state'i yazar ("snapshot mode"). Aynı mod, journal arayüzünü uygulamayan test çiftlerinde de çalışır.

## Doğruluk değişmezleri ve testleri

Hepsi [`test/article_archive_journal_test.dart`](../../test/article_archive_journal_test.dart) içinde (19 test). Mevcut tüm depolama testleri ek olarak journal modunda koşar, çünkü `FileObservedArticlePersistence` artık journal'ı uygular.

| Değişmez | Test | Bozunca kırılıyor mu |
|---|---|---|
| Yarıda kalmış ekleme (eksik frame) okuyucuya görünmez; sonraki yazar keser | `an interrupted append is ignored…` | Evet: kesme kaldırılınca kırmızı |
| Checksum'ı tutmayan son frame yarım sayılır | `a final frame failing its checksum…` | Evet |
| Arkasından bayt gelen bozuk frame fail closed'dur; dosyalar değişmez | `a corrupt frame with more frames after it…` | — |
| Başarısız ekleme geri kesilir, iz bırakmaz | `a failed append is rolled back…` | — |
| Snapshot ile log arasındaki compaction çökmesi veri kaybettirmez; eski generation'da önbelleği olan yazar yeni snapshot'ı görüp eklemeden önce yeniden yükler | `a crash between snapshot and log loses nothing` | Evet: generation kontrolü kaldırılınca kırmızı |
| `mutateMany` tek frame'dir; sonraki ref öncekinin sonucunu görür | `mutateMany is one frame…` | — |
| v2 migration'ı bir kez yapılır ve sonra v2 boşaltılır; okunamayan v2 fail closed'dur, hiçbir şey yazılmaz | migration testleri | — |
| Yalnız meta değişikliği gövdeyi yazmaz (yama); değişiklik yoksa yazım yok | `a meta-only update writes a patch…` | — |
| Aynı anda gelen soğuk okumalar tek tam yükleme paylaşır | `concurrent cold reads share one full load` | Evet: paylaşım kaldırılınca kırmızı |
| `wipeAll` journal'ı ve tüm eski arşivleri boşaltır, epoch çitini korur | `wipeAll empties…` | — |
| Kernel kilidi tutulurken yazım `failed` olur; önbelleği olan okuma bloklanmaz (Phase 3: önbelleği olmayan okuma bekler); kilit dosyası silinmez | kernel lock testleri, `journal_visibility_test` | — |
| Başka bir isolate'teki yazarlarla aynı anda 60 yazım kayıpsızdır | `writers in another isolate…` | — |

Test çiftleri (`_BeforeLock`, `_BeforeWrite`, `_FailingWrites`), ortak [`test/support/delegating_journal.dart`](../../test/support/delegating_journal.dart) mixin'iyle journal'ı iletir. Böylece yarış testleri üretimdeki modda koşar. `_BeforeWrite` ve `_FailingWrites` hem `write`'ta hem `appendLog`'da durur ya da hata verir; anlamları değişmedi.

## Ölçümler

**Ortam:**

- Host VM, JIT (`flutter test`), i7-13650HX.
- btrfs (`compress=zstd:1`), NVMe.
- 3 tam tur. Eski tasarım (`f02d305`) ile journal aynı veri setiyle ve aynı benchmark koşturucusunda ölçüldü.
- Gerçekçi gövdeler (medyan 16 KiB), [ADR-001](ADR-001-storage-body-separation.md) veri seti.

**"UI donması" ölçümü:** işlem sırasında 1 ms'lik bir timer'ın çalışamadığı en uzun aralık. Bu, işlemin çağıran isolate'e koyduğu senkron iştir; UI isolate'inde ekranın donduğu süreye karşılık gelir. Timer aralığı yüzünden alt sınırı ~1–2 ms'dir.

Hücreler: 3 turun medyanlarının ortancası. Eski tasarımın JSON'ları `run{1,2,3}/baseline_{n}.json`, journal'ınkiler `run{1,2,3}/journal_{n}.json`.

| İşlem | Kayıt | Eski: süre | Eski: UI donması | Journal: süre | Journal: UI donması | Hızlanma (süre) |
|---|---:|---:|---:|---:|---:|---:|
| Tek kayıt, meta güncelleme | 1.000 | 215,9 ms | 153,1 ms | **1,27 ms** | **1,6 ms** | 170× |
| Tek kayıt, gövde güncelleme | 1.000 | 214,3 ms | 149,9 ms | **2,08 ms** | **2,0 ms** | 103× |
| `mutateMany` ×20 (meta) | 1.000 | 219,3 ms | 150,8 ms | **1,99 ms** | **1,9 ms** | 110× |
| `mutateMany` ×300 (sahiplik değişimi; en büyük gerçek çağıran, temizlik geçişi) | 1.000 | — | — | **5,58 ms** | **4,5 ms** | — |
| Sıcak okuma | 1.000 | 74,9 ms | 68,8 ms | **0,27 ms** | **0,4 ms** | 277× |
| Listeleme | 1.000 | 76,2 ms | 79,4 ms | **4,59 ms** | 11,8 ms | 17× |
| Soğuk okuma (ilk yükleme) | 1.000 | 138,0 ms | 133,9 ms | 140,3 ms | **6,5 ms** | 1× (süre), 21× (donma) |
| Tek kayıt, meta güncelleme | 10.000 | 2.369 ms | 1.581 ms | **1,34 ms** | **1,6 ms** | ~1.770× |
| Sıcak okuma | 10.000 | 824,9 ms | 729,3 ms | **0,28 ms** | **0,5 ms** | ~2.900× |
| Soğuk okuma | 10.000 | 1.408 ms | 1.343 ms | 1.463 ms | **70,9 ms** | 1× (süre), 19× (donma) |

100 ve 5.000 kayıt JSON'larda. Meta güncellemesi 100 kayıtta 29,9 ms'den 1,31 ms'ye, 5.000'de 1.064 ms'den 1,27 ms'ye iner.

**Kuyruk gecikmesi:** Tek tük 70 ms'lik süre örnekleri var (100 kayıtta güncelleme, 1.000'de `append_flush` adımı). Bunlar diskteki `fsync` gecikmeleridir; aynı anlarda UI donması ≤3 ms kalır.

**Meta değişikliği gövdeyi yazmaz.** Delta, yalnız değişen alanları taşıyan bir yamadır (`p`). Hiçbir şeyi değiştirmeyen bir güncelleme hiç yazmaz.

### Tek güncellemenin dökümü (1.000 kayıt, medyan)

| Adım | Süre |
|---|---:|
| Kernel kilidini alıp bırakmak | 0,04 ms |
| Snapshot'ın ilk baytlarından generation okumak | 0,05 ms |
| Log'un görülmemiş kuyruğunu okumak | 0,11 ms |
| Frame'i eklemek + `fsync` | **1,01 ms** |
| **Toplam ölçülen güncelleme** | **1,27 ms** |

Kalan ~0,06 ms, delta'nın kurulması ve kodlanmasıdır.

Snapshot ve log her değiştirildiğinde (yayımlama, compaction, log yenileme) dizin `fsync`'lenir. Böylece dosya adları bir güç kesintisinden sonra da kalıcıdır. Bu, tek güncellemenin yolunda yoktur.

### Tek seferlik ve seyrek maliyetler

| İşlem | Kayıt | Süre | UI donması |
|---|---:|---:|---:|
| v2→v3 göçü (güncellemeden sonraki ilk açılışta bir kez, yardımcı isolate) | 1.000 | 294,7 ms | **10,5 ms** (isolate'e taşımadan önce 236 ms) |
| v2→v3 göçü | 10.000 | 3.115 ms | 148 ms |
| Compaction'lı mutasyon (log snapshot boyutunu geçince; 1k'da ~21 MB eklemede bir kez) | 1.000 | 292,5 ms | 10,9 ms |
| Compaction'lı mutasyon | 10.000 | 3.045 ms | 82,7 ms |

Compaction ve göç yardımcı isolate'te çalışır. UI isolate'ine düşen payın sebebi bilinmiyor; profillenmedi.

### Android (AOT, emülatör)

Yalıtılmış AVD `dondurma-hardening`: Android 17, x86_64, profile build. Giriş noktası [`tool/device_smoke/journal_smoke.dart`](../../tool/device_smoke/journal_smoke.dart), 1.000 sentetik kayıt. Ham sonuç: [android_profile_smoke.json](benchmarks/journal/android_profile_smoke.json).

| Ölçüm | Değer |
|---|---:|
| Göç doğru, v2 boşaltıldı | evet, evet |
| İki isolate'ten aynı anda 40 + 40 yazım | 80/80 uygulandı, 1.080 kayıt |
| Tek güncelleme, medyan / en kötü | 1,71 / 9,8 ms |
| Tek güncelleme, UI donması medyan / en kötü | 1,5 / 4,3 ms |
| Soğuk okuma, süre / UI donması | 36,7 / 6,0 ms |
| Göç (tek sefer), süre / UI donması | 343 / **181 ms** |
| Compaction, süre / UI donması | 321 / **144 ms** |

Android'de göç ve compaction, yardımcı isolate'e rağmen UI'yi ~150–180 ms donduruyor; host'ta bu 10 ms'dir. Yalnız çözen soğuk okuma 6 ms donduruyor, yani sebep basitçe çözme işi değil. Sebep bilinmiyor; gerçek cihazda profil çıkarılmalı.

Compaction 1k kayıtta ~1.300 güncellemede bir olur, göç ise yalnız bir kez. Workmanager isolate'i bu duman testinde koşmadı. O isolate aynı native kilit bağlamasını lifecycle gate için zaten kullanıyor.

### Bilinen sınırlar

- **10k kayıtta kilit:** Compaction kilidi ~3 s tutar. Bu, 2 s'lik zaman aşımını geçer. O pencerede diğer isolate'in (Workmanager) bir yazımı `failed` döner ve sözleşmeye göre sonra yeniden dener; veri kaybı yoktur. Ürünün beklenen ölçeği (≤300 geçici + yer imleri) bunun çok altındadır. Ölçek büyürse ADR-001'in body separation'ı compaction'ı küçültür.
- **Soğuk okuma süresi düşmedi:** İlk yükleme yine tüm snapshot'ı okur ve çözer; yalnız UI isolate'inden çıkarıldı.
- **Platform kapsamı:** Journal testleri Linux host'ta ve Android emülatöründe koştu. Windows ve macOS için `desktop-build.yml`'a bir test adımı eklendi.

## Tabana göre

[MAX-PERFORMANCE.md](MAX-PERFORMANCE.md) §2'deki taban, aynı diskte tek bir dayanıklı küçük yazımdı: 0,97–1,20 ms.

Journal'ın tek güncellemesi 1,27 ms'dir ve bunun 1,01 ms'si append + `fsync`'tir. Kalan 0,26 ms, başka bir isolate'in yazımını görmek ve generation'ı doğrulamak için yapılan üç küçük okumadır (kilit 0,04, snapshot başı 0,05, log kuyruğu 0,11). Bunlar olmadan çapraz isolate tutarlılığı ve compaction çökmesine karşı güvenlik kaybolur.

## Sonuçlar

- Dosya biçimi değişti: v3 snapshot + log + `.flock`. Eski bir sürüme geri dönülürse eski sürüm boşaltılmış v2'yi okur ve çevrimdışı arşivi boş görür. Play/App Store sürüm düşürmeye izin vermediği için pratikte kaldırıp yeniden kurma gerekir.
- Arşiv ~1× veri boyutundadır, artı en fazla snapshot boyutu kadar log. Disk kullanımı en kötü 2×'tir (native). Web'de (Hive) v2 anahtarı göçten sonra boşaltılmaz; orada eski kopya reset'e kadar kalır.
- Göç tamamlanıp dizin `fsync`'lendikten sonra v2 boş bir state'e yazılır. Böylece sonradan silinen makalelerin gövdeleri eski dosyada kalmaz.
- v1 (schema 1) dosyası, eski davranış gereği göçten sonra değişmeden kalır ve reset'te temizlenir.
- Web değişmedi.

## Değişen dosyalar

- [`lib/services/archive_journal.dart`](../../lib/services/archive_journal.dart): saf format. I/O yok, web'de de derlenir.
- [`lib/services/observed_article_persistence.dart`](../../lib/services/observed_article_persistence.dart): `ArchiveJournal` arayüzü.
- [`lib/services/observed_article_persistence_io.dart`](../../lib/services/observed_article_persistence_io.dart): dosya journal'ı, `KernelLockedArchivePersistence`, `createArchivePersistence`.
- [`lib/services/article_record_store.dart`](../../lib/services/article_record_store.dart): journal ve snapshot modu. Herkese açık API aynı kaldı.
