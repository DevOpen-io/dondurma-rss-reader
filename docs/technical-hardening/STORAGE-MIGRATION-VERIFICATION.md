# Depolama göçü doğrulaması (Phase 4 G)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-003](ADR-003-indexed-storage.md) · Ham veri: [benchmarks/phase4/](benchmarks/phase4/)

Dal: `feat/indexed-storage`. Göç yalnız `DONDURMA_INDEXED_STORAGE=true` ile derlenen sürümde çalışır; varsayılan derleme journal'da kalır.

## Protokol (durum makinesi)

Göç, dizinli arşivin ilk işleminden önce bir kez çalışır (`ArticleRecordStore.migratingTo`). Başarısız olursa işlemler kapalı kalır (okuma boş/null, yazım `failed`) ve sonraki işlem göçü yeniden dener.

| # | Adım | Nerede | Not |
|---:|---|---|---|
| 1 | Biçimi belirle | depo | Veritabanı etkinse (`meta.activated = 1`) dur. v3 yoksa v1/v2 önce journal'ın mevcut, test edilmiş göçüyle v3'e geçer |
| 2 | Kaynağın tutarlılığı | çalışan | Journal kurtarma kuralları: bozuk başlık, desteklenmeyen biçim, generation boşluğu, tam ama checksum'ı tutmayan frame → göç reddedilir, kaynak korunur |
| 3 | Bekleyen kurtarma | depo | Journal'ın kilitli yüklemesi yarım kuyruğu keser; yarım kalmış bir önceki göçün geçici veritabanı silinir |
| 4 | Disk alanı | çalışan | Gerekli: snapshot + log + 8 MiB. Apple'da sorgu yok (gerekçe bildirimi) |
| 5 | Özel sahiplik | çalışan | Journal yazarlarının kapısı ve kilidi (aynı sıra), göç bitene kadar tutulur |
| 6 | Uyumsuz işler | — | Kilit altında journal yazımı olamaz; diğer isolate'in dizinli deposu aynı göçü bekler |
| 7 | Durumun kaydı | çalışan | Durum dosya sisteminde: `…db.migrating` var → yarım; `…db` var → etkin |
| 8 | Ayrı veritabanı | çalışan | `…article-archive.db.migrating`, WAL + `synchronous=FULL` |
| 9 | Akıtarak kopyalama | çalışan | Snapshot bayt bayt taranır; her girdi tek tek çözülür; 1.000 kayıtlık işlemler; log frame'leri sırayla uygulanır |
| 10–18 | Doğrulama | çalışan | `integrity_check`. Log'un dokunmadığı her kayıt, damga ve karantina kaydı snapshot'la yapısal olarak eşit. Log'un dokunduğu kayıtlar ve damgalar, snapshot'taki tabanlarına log bellekte yeniden uygulanarak eşit. Kayıt, damga ve karantina sayıları ile epoch eşit. Kimlikler, meta veri, gövde, sahiplik, generation, tombstone ve medya manifesti kaydın JSON'unun parçası olduğu için hepsi bu karşılaştırmaya girer |
| 19 | Bütünlük | çalışan | `meta.activated = 1`, `wal_checkpoint(TRUNCATE)`, bağlantı kapalı: veritabanı tek ve eksiksiz dosya |
| 20 | Atomik etkinleştirme | çalışan | `rename(…db.migrating → …db)` + dizin fsync. **Etkinleştirme noktası budur.** Ardından v3 snapshot ve log silinir, dizin fsync'lenir |

Bellek, en büyük tek kayıt + bir okuma parçası (1 MiB) ile sınırlıdır. Bunun dışında yalnız log'un dokunduğu kayıtlar bellekte tutulur.

## Hata ve geri dönüş politikası

| Durum | Ne olur |
|---|---|
| Etkinleştirmeden önce başarısız | Kaynak dokunulmamış; geçici veritabanı bir sonraki denemede silinir. Arşiv o oturumda kapalı kalır, sonraki işlemde yeniden denenir |
| Yarıda kesildi (süreç öldü) | `…db.migrating` kalır; sonraki açılış onu siler ve kaynaktan baştan kurar |
| Etkinleştirildi, kaynak silinmeden süreç öldü | Sonraki açılış veritabanını gerçek sayar ve kalan kaynağı (artık bayat) kilit altında siler |
| Etkinleştirmeden hemen sonra hata | Veritabanı etkin ve doğrulanmış; kaynak yok. Arşiv veritabanından çalışır |
| Etkinleştirmeden sonra yeni yazımlar | Yalnız veritabanında; eski bir kopya olsaydı da bayat olurdu |
| Eski sürüme dönüş | **Kayıpsız değil.** Eski sürüm v3/v2'yi boş bulur ve boş arşiv gösterir; veritabanını okumaz. Dışa aktarma uygulanmadı. Silinen içeriğin gizli bir kopyasını süresiz tutmamak için kaynak saklanmıyor |
| Fabrika sıfırlaması | Veritabanı tek işlemde boşaltılır, `VACUUM` ile silinen satırlar dosyadan atılır, WAL `TRUNCATE` edilir, yarım göç dosyaları silinir, journal'ın v3/v2/v1 dosyaları journal'ın `wipeAll`'ı ile temizlenir |

## Testler

[`test/indexed_migration_test.dart`](../../test/indexed_migration_test.dart) (11), [`test/archive_stream_test.dart`](../../test/archive_stream_test.dart) (2), [`test/storage_contract_test.dart`](../../test/storage_contract_test.dart) (iki arka uç, 22).

| Senaryo | Test | Sonuç |
|---|---|---|
| Boş arşiv | *no archive at all* | geçti |
| Küçük arşiv (snapshot + log: yama, değiştirme, silme, damga, epoch) | *a v3 snapshot with a log migrates exactly* | geçti |
| Büyük arşiv (2.000 kayıt, gövdeli) | *a larger archive* | geçti |
| v2 (journal göçü üzerinden) | *a v2 archive goes through the journal migration first* | geçti |
| v1 | Doğrudan test yok; v1 → v3 journal'ın mevcut testleriyle (`article_archive_journal_test`), v3 → veritabanı yukarıdakilerle | kısmi |
| Bozuk kaynak | *a damaged source fails the migration* | geçti |
| Yetersiz disk alanı | *too little free space refuses before writing anything* | geçti |
| Yarıda kalmış göç | *a migration that died part way starts over* | geçti |
| Etkinleştirme sonrası kaynak kalması | *activated but the source not yet removed* | geçti |
| Tekrarlanan göç | *migration runs once* | geçti |
| Eşzamanlı (iki isolate) | *two isolates migrating at once* | geçti |
| Göç sırasında sıfırlama | *a reset during the migration leaves everything empty* | geçti |
| Gerçek süreç sonlandırma | [`tool/crash/run_migration_kill_loop.sh`](../../tool/crash/run_migration_kill_loop.sh), 20 tur, 0–1.500 ms'de SIGKILL | **20/20** ([ham](benchmarks/phase4/migration_kill_loop_20_rounds.txt)): öldürme kurulum sırasında, etkinleştirmeden sonra ve başlamadan önce düştü; her seferinde içerik birebir, geride kaynak/geçici dosya yok. Son başlıkta (`cdbacb7`) yeniden: **20/20** ([ham](benchmarks/phase4/migration_kill_loop_20_rounds_cdbacb7.txt)) |
| Kopyalama sırasında disk dolması | Ayrıca enjekte edilmedi (alan kontrolü önceden reddediyor; SQLite yazım hatası göçü başarısız kılar, kaynak korunur) | test yok |
| Yedek/geri yükleme sonrası | Yedek, arşivi içermiyor (yer imleri Hive'da); ayrıca test edilmedi | test yok |
| Duplicate GUID'ler | Kimlik `[feedUrl, id]`; aynı id iki kaynakta iki kayıt (sözleşme testleri ve journal testleri) | dolaylı |

**Mutasyon kontrolleri:** Log yeniden oynatılmayınca ve kopyada bir alan düşürülünce doğrulama göçü reddetti; testler kırmızıya döndü.

## Ölçümler

Host JIT, bu makine; tek koşu. Ham: `benchmarks/phase4/migration_{1000,10000,50000}.json`.

| Kayıt | Kaynak | Veritabanı | Göç + doğrulama | UI donması | Sürecin tepe RSS'i |
|---:|---:|---:|---:|---:|---:|
| 1.000 | 21 MB | 23 MB | 0,6 sn | 3,4 ms | 176 MB |
| 10.000 | 214 MB | 235 MB | 5,8 sn | 4,8 ms | 230 MB |
| 50.000 | 1.079 MB | 1.179 MB | 30,6 sn | 3,8 ms | 418 MB |

İlk ölçümde göç 10k'da 26,7 sn, 50k'da 134 sn sürüyordu. Tarayıcı baytları tek tek kopyalıyordu ve doğrulama her kaydı iki kez JSON'a kodluyordu. Dilim kopyası ve yapısal karşılaştırmayla süre yukarıdaki değerlere indi; doğrulamanın kapsamı değişmedi.

**Göç sırasında arşiv beklemededir.** Liste ekranı Hive'daki anlık görüntüden gelir ve etkilenmez; çevrimdışı gövdeler ve kayıt yazımları göç bitene kadar bekler. 50k'lık bir arşivde bu ~30 sn demektir ve telefonda daha uzun olabilir. Bu süre ölçülmedi.

**Tepe disk:** v3 kaynağı + yeni veritabanı (~2,1×), etkinleştirmeye kadar.

## CI'da görülen eşzamanlı göç hatası (`087b7cd`)

Linux CI'da tam suite içinde "two isolates migrating at once end with one verified database" bir kez başarısız oldu: ikinci isolate 200 yerine 0 kayıt gördü. Başarısız bir göç adımı `listRecords`'ta boş liste olarak döner (fail closed), yani ikinci isolate'in göç adımı bir istisna aldı. Yerelde tek çekirdekte 20/20 geçti; üretilemedi.

Kodda bulunan bir yol: etkinlik kontrolü (`_isActive`) veritabanını meşgul zaman aşımı olmadan açıyordu. Başka bir bağlantı o anda kilit tutuyorsa (WAL kurulumu, kurtarma, checkpoint) adım anında başarısız oluyordu; diğer bütün açılışlar 2 sn bekler. Yeni test ("an active database briefly locked by another connection still opens") bunu yeniden üretti ve düzeltmeden önce başarısız oldu. `bc46d80` ile kontrol de bekliyor ve yeniden deniyor.

**CI'daki hatanın bu yol olduğu kanıtlanmadı.**
