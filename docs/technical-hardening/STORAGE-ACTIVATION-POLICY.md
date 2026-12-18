# Depolama etkinleştirme politikası

[Teknik sağlamlaştırma dizini](README.md) · [ADR-003](ADR-003-indexed-storage.md) · [Göç doğrulaması](FINAL-MIGRATION-VERIFICATION.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md)

Bu belge makale arşivinin hangi arka ucu kullandığını kimin belirlediğini anlatır. Kod: `ArticleRecordStore.selecting` ([`article_record_store.dart`](../../lib/services/article_record_store.dart)), sınıflandırıcı `_Engine._classify` ve göç `_Engine._migrate` ([`indexed_archive.dart`](../../lib/services/indexed_archive.dart)). Testler: [`test/indexed_backend_identity_test.dart`](../../test/indexed_backend_identity_test.dart), [`test/indexed_migration_test.dart`](../../test/indexed_migration_test.dart).

## Güncel durum (SQLite aktivasyonu, 2026-12-18)

- **Android, macOS, Linux ve Windows'ta varsayılan AÇIK** (`feat/sqlite-activation`, sürüm 1.9.0+24).
  - Define verilmeyen üretim build'i bu platformlarda ilk açılışta Journal'ı SQLite'a taşır (`PlatformCaps.indexedStorageByDefault`).
  - **iOS'ta kapalı:** fiziksel iPhone kabulüne kadar Journal kalır; var olan bir veritabanı yine açılır.
  - Web'de indexed arşiv yok; tarayıcı depolaması aynı kaldı.
- **Açık define her zaman kazanır.** `--dart-define=DONDURMA_INDEXED_STORAGE=false` ileriye uyumlu geri alma build'idir:
  - yeni göç başlatmaz;
  - etkin veritabanını açar, okur ve yazar;
  - boş journal başlatmaz.
  - Android cihazda ve masaüstü runtime sürücüsünde doğrulandı ([SQLITE-ACTIVATION-REPORT.md](SQLITE-ACTIVATION-REPORT.md)).
- **Bir platform kriterleri karşılamazsa** `indexedStorageByDefault`'tan çıkarılır. Orada Journal varsayılan olur; önceden taşınmış veritabanları yine açılır (aşağıdaki kural: diskteki durum yetkili).
- **Yedek uyumluluğu:** biçim `dondurma-backup` v1 değişmedi.
  - Journal build'inin dışa aktarımı SQLite build'ine birebir geri yüklendi (5K).
  - 1.7.0'ın verisi yükseltmede birebir korundu (1K).
- **Eski, SQLite'ı tanımayan sürüme dönüş güvenli değil.** Arşivi boş görür ve yeni yazımlarını içeri alınmayan bir journal'a koyar. Ayrıntı aşağıda: "Gerçekten eski sürümlere dönüş".
- **Önceki durum** (final stabilization): varsayılan kapalıydı, etkinleştirme ayrı bir karardı.

## Kural

Yetkili arka uç diskte olandır, derleme bayrağı değil.

| Diskte | Bayrak (`DONDURMA_INDEXED_STORAGE`) | Seçilen | Not |
|---|---|---|---|
| Veritabanı dosyası veya WAL'ı var | açık ya da kapalı | SQLite | Yalnız etkin (`active`) olarak açılır; başka her durumda kapalı kalır (aşağıda) |
| Veritabanı yok | açık (1.9.0'dan itibaren Android/macOS/Linux/Windows varsayılanı) | Göç, sonra SQLite | Journal kaynağı doğrulanınca etkinleşir |
| Veritabanı yok, kalıcı göç hatası kaydı var | açık | Journal | `.migration-failed`, aynı göç kodu sürümüyle yazılmışsa |
| Veritabanı yok | kapalı | Journal | Geri alma build'i (`=false`), iOS varsayılanı ve web; 1.9.0'dan önceki üretim davranışı |

Bayrak yalnız göçü başlatma iznidir. Etkinleştirmeden sonra bayrağı kapalı bir derleme veritabanını açar, yeni ve boş bir journal başlatmaz. Bu, bayrak kapalı derlemelerde de indexed Dart kodunun derlenmesi demektir; ADR-003'teki "bayrak kapalıyken indexed kod derlemeden atılıyor" bilgisi artık geçerli değil.

## Veritabanı durumları

Sınıflandırıcı veritabanını değiştirmeden okur (salt okunur bağlantı, meşgulse busy timeout kadar bekler).

| Durum | Ne zaman | Göç | Uygulama |
|---|---|---|---|
| `absent` | Dosya yok ya da boş ve WAL'da veri yok; veya hiç tablo yok | Kurup etkinleştirebilir (yalnız bayrak açıkken) | — |
| `active` | Desteklenen şema, `meta.activated = 1` | Kurmaz; yanındaki journal'ı emekliye ayırır | Normal çalışır |
| `candidate` | Desteklenen şema, etkinleştirilmemiş | Dokunmaz | Kapalı (yazım `failed`) |
| `unsupported` | Bilinmeyen `user_version` (daha yeni uygulama) | Dokunmaz | Kapalı |
| `corrupt` | SQLite "veritabanı değil" / "bozuk" | Dokunmaz | Kapalı |
| `unavailable` | Kilitli, izin yok, G/Ç hatası | Dokunmaz, sonra yeniden dener | Geçici olarak kapalı |
| `unknown` | Boş dosya + dolu WAL, eksik tablolar, eşlenmemiş hata | Dokunmaz | Kapalı |

- Kurma ve etkinleştirme (`rename`) yalnız `absent` durumdan yapılır ve journal kilidi alındıktan sonra durum yeniden kontrol edilir.
- `candidate`, `unsupported`, `corrupt` ve `unknown` kalıcıdır: işlem başına bir kez denenir ve sonuç kilitlenir, her çağrıda yeniden denenmez.
- Kapalı arşiv boş arşiv değildir. `ArticleRecordStore.availability()` `migrating` / `unavailable` döner. Makale ekranı yer imli bir makalede "Kaydedilemedi" yerine arşivin güncellendiğini ya da açılamadığını ve kayıtlı makalelerin silinmediğini söyler.

Phase 4 kodu bu durumların hepsini "etkin değil" diye tek bir `false`'a indiriyordu. Göç de `false` görünce boş bir veritabanını eski dosyanın üstüne taşıyordu. Yeniden üretildi: daha yeni şema, etkinleştirilmemiş veritabanı ve yalnız WAL'da verisi olan veritabanı üzerine yazıldı (3 test eski kodda başarısız).

## Etkin veritabanının yanında bir journal

İki farklı sebeple oluşabilir:

1. **Göç kaynağının kalıntısı.** Etkinleştirme ile kaynak silme arasında süreç ölmüştür. Veritabanı kurulurken kaynağın parmak izi (anlık görüntü ve log boyutları, değişiklik zamanları) `meta.source` olarak yazılır. Parmak izi eşleşiyorsa veya journal kanıtlanabilir biçimde boşsa journal silinir.
2. **Eski bir uygulamanın yazdıkları.** SQLite bilmeyen bir sürüm (ör. `feat/technical-hardening` veya bugünkü `main`) veritabanını görmez, yeni bir journal başlatır ve ona yazar. Parmak izi eşleşmez. Journal silinmez; `<anlık görüntü>.orphan-<ms>` ve `<log>.orphan-<ms>` adlarıyla kenara alınır. Uygulama bu dosyaları okumaz, fabrika ayarlarına dönüş siler.

Phase 4 kodu ikinci durumu da kalıntı sayıp sessizce siliyordu.

## Gerçekten eski sürümlere dönüş

- SQLite bilmeyen bir sürüm journal'ı bulamaz ve arşivi boş görür. Veritabanına dokunmaz; içindekiler silinmez.
- O sürümde yapılan yeni kaydetmeler yeni bir journal'a gider. Tekrar SQLite sürümüne geçildiğinde veritabanı yetkili kalır, eski sürümün yazdıkları `.orphan-` olarak saklanır ama içeri alınmaz.
- Eski sürümün fabrika ayarlarına dönüşü veritabanını silmez. Tekrar SQLite sürümüne geçildiğinde o veriler geri görünür.
- Sonuç: geri dönüş kayıpsız değildir ve kayıpsız olduğu iddia edilmez. Üretimde SQLite'ı açmadan önce bu, sürüm notunda ve mağaza politikasında (geri alma yok) karşılanmalıdır.

### Üretimde geri alma

SQLite etkinleştirildikten sonra üretimde geri alma, **SQLite'ı tanıyan ve ileriye uyumlu bir uygulama derlemesiyle** yapılmalıdır: göçü kapatan (bayrak kapalı) ama veritabanını açabilen, aynı ya da daha yüksek `versionCode`'lu bir derleme. Yukarıdaki kurala göre böyle bir derleme etkin veritabanını açar, verileri görünür kalır.

Eski, yalnız journal bilen bir ikili (bugünkü `main` ya da `feat/technical-hardening`) geri alma aracı **değildir**: arşivi boş görür ve yeni yazımları sonradan içeri alınmayan bir journal'a koyar. Mağazalar zaten daha düşük `versionCode`'a geri dönüşe izin vermez; yan yükleme (`adb install -d`) ile yapılırsa yukarıdaki kayıp geçerlidir.

Bu politika kayıpsız eski sürüme dönüş ya da fiziksel güvenli silme vaat etmez.

## Yayının kalıcılığı (Phase 5 kabul)

Kaynak journal yalnız veritabanının yeni yerine taşınması (`rename`) dizin senkronizasyonuyla kalıcı hale geldikten sonra silinir ya da kenara alınır. Bu hem ilk göç yolunda (`_activate`) hem de veritabanını zaten etkin bulan sonraki denemelerde (`_retireSource`, kurtarma ve yeniden deneme yolu) geçerlidir: ikisi de önce `_syncPublished` çağırır. Senkronizasyon başarısızsa çağrı hata verir ve kaynak olduğu gibi kalır; senkronizasyonun başarılı olduğu ilk denemede emekliye ayrılır.

Önceden `_retireSource` dizini kaynağı sildikten sonra senkronize ediyordu. Rename'den sonraki senkronizasyon başarısız olup bir sonraki deneme kaynağı silerse, ikisi arasındaki bir güç kaybında rename'in kalıcı olduğu kanıtlanmamıştı. Test: `indexed_migration_test.dart`, "the directory sync after the rename fails, on every retry too" (düzeltmeden önce başarısız).

## Kalıcı göç hatası

- Göç kaynağı hasarlıysa (anlık görüntüsüz log, bozuk kare, desteklenmeyen biçim) ya da kurulan kopya doğrulanamıyorsa, kaynak olduğu gibi kalır.
- Veritabanının yanına `.migration-failed` yazılır (`{"code": IndexedArchive.migrationCode, "reason": ...}`). Sonraki açılışlar göçü yeniden denemez, journal yetkili kalır.
- `migrationCode` değişince (göç kodu düzeltildiğinde) bir kez daha denenir. Fabrika ayarlarına dönüş kaydı siler.
- Geçici hatalar (yer yok, disk dolu, kilit meşgul, G/Ç) kaydedilmez. Aynı işlemde sonraki çağrıda yeniden denenir; yarım kopya hemen silinir.

## Fabrika ayarlarına dönüş

| Durum | Davranış |
|---|---|
| `active` | Yerinde boşaltılır (`DELETE` + `VACUUM` + `wal_checkpoint(TRUNCATE)`); diğer isolate'lerin açık bağlantıları geçerli kalır |
| `absent`, `candidate`, `unsupported`, `corrupt`, `unknown` | Eski `-wal`, `-shm`, `-journal` önce silinir (yeni dosyaya eski WAL uygulanmasın diye). Boş, etkin yeni bir veritabanı kurulup eskisinin üstüne taşınır |
| `unavailable` | Hata; sıfırlama bekleyen kalır, sonraki açılışta kurtarma yeniden dener |

Ayrıca silinenler:
- `.migrating` (yarım kopya);
- `.migration-failed`;
- `.orphan-*` journal'lar;
- v1/v2/v3 journal dosyalarının içerikleri (boş durumla yeniden yazılır);
- liste anlık görüntüsü;
- çevrimdışı medya;
- uygulamanın görsel önbellekleri (TH-027).

Journal arka uçlu bir derlemede de önceki bir SQLite derlemesinin bıraktığı `.migrating`, `.migration-failed` ve `.orphan-*` silinir.

Sözleşme mantıksal silmedir. Flash bellekte fiziksel güvenli silme garanti edilmez. Hive kutuları `clear()` ile boşaltılır, eski baytlar Hive'ın bir sonraki sıkıştırmasına kadar dosyada kalabilir. Görsel önbelleğin kendi dizin kutusu da aynı şekilde mantıksal olarak boşalır.

## Eşzamanlılık

- Aynı süreçte iki isolate (UI ve WorkManager) aynı kuralla seçer.
- Göç journal'ın yazar kapısını ve kilidini tutar; ikinci göç kilit alındıktan sonra `active` görüp yalnız kaynağı emekliye ayırır.
- Bayrak kapalı derleme göç yapmaz.
- Kalıcı hata kaydı bulunan açılışta iki isolate da journal'ı seçer. Veritabanı varsa kayıt hiç okunmaz.
- Kontrolsüz çift yazar yoktur: journal'ı seçen bir isolate'in yanında aynı açılışta veritabanını etkinleştiren bir isolate olamaz, çünkü journal yalnız veritabanı yokken ve göç izinsiz ya da engelliyken seçilir.
