# Göç son doğrulaması (Phase 5 B)

[Teknik sağlamlaştırma dizini](README.md) · [Etkinleştirme politikası](STORAGE-ACTIVATION-POLICY.md) · [Phase 4 göç doğrulaması](STORAGE-MIGRATION-VERIFICATION.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md)

Phase 4 belgesindeki protokol geçerli. Bu belge Phase 5'te bulunan hataları, eklenen testleri ve yeni ölçümleri anlatır. Bütün kod `feat/indexed-storage` dalında.

## Yeniden üretilen ve düzeltilen

| # | Hata | Nasıl üretildi | Düzeltme |
|---|---|---|---|
| B1 | Etkinlik kontrolü yalnız `true/false` dönüyordu. Daha yeni şemalı, etkinleştirilmemiş ya da yalnız WAL'ında veri olan bir veritabanı `false` sayılıyordu; göç boş bir veritabanını onun üstüne `rename` ediyordu | `indexed_backend_identity_test` grubu "a database this build cannot vouch for…": eski kodda 3 test başarısız, yazım `applied` döndü | Sınıflandırıcı ve politika ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md)); `0e0b539` |
| B2 | Bayrak kapalı bir derleme etkin veritabanını görmüyor, boş bir journal başlatıyordu. Bayrak tekrar açılınca o journal "kalıntı" sayılıp siliniyordu | Kod okuma; test "flag on: the journal migrates; a later build with the flag off keeps the database…" | Disk tabanlı seçim, parmak izi, `.orphan-`; `0e0b539` |
| B3 | Sıfırlama `_ready()` üzerinden gidiyordu: bozuk, desteklenmeyen ya da göçü başarısız bir veritabanında sıfırlama `false` dönüyordu ve veritabanı yerinde kalıyordu | Kod okuma; "factory reset under every backend state" grubu | `IndexedArchive.reset`; `0e0b539` |
| B4 | Log ağırlıklı bir journal'da göç belleği kayıt sayısıyla doğrusal büyüyordu: 50k kayıtta 3,6 GB | `phase4_migration_bench_test` + `BENCH_MODIFIED` (aşağıda) | Akışlı log okuma, doğrulama için geçici SQLite dosyası; `82f625f` |
| B5 | Kalıcı hatalarda her çağrı göçü yeniden deniyordu | Kod okuma; "the failure is latched" testi | İşlem başına kilitleme + `.migration-failed`; `0e0b539` |
| B6 | Kullanılamayan arşiv uygulamada "Kaydedilemedi" olarak görünüyordu | `article_page_provider_test` "a missing record in an archive that cannot be opened…" | `availability()` ve makale ekranı uyarısı; `52988f0` |

## Eklenen hata enjeksiyonu testleri

Test kancası `IndexedArchive.debugFault`, worker isolate'inde gerçek SQLite ve dosya sistemi üzerinde tek bir adımı başarısız kılar (`test/indexed_migration_test.dart`).

| Adım | Beklenen | Sonuç |
|---|---|---|
| Kopyalama sırasında disk dolu (`SQLITE_FULL`, 10. kayıttan sonra) | Hiçbir şey etkinleşmez, kaynak aynen kalır, yarım kopya silinir, sonraki deneme başarılı | Geçti |
| Checkpoint başarısız | Aynı | Geçti |
| Etkinleştirme `rename`'i başarısız | Aynı (yarım kopya sonraki denemede silinir) | Geçti |
| `rename`'den sonra dizin senkronizasyonu başarısız | Bu çağrı başarısız. Sonraki çağrılar etkin veritabanını bulur ama kaynağı silmeden önce dizini senkronize eder; senkronizasyon başarısız oldukça kaynak kalır. Senkronizasyonun başarılı olduğu ilk çağrı kaynağı parmak izinden tanıyıp siler, yetim dosya kalmaz (`7385fe4`; düzeltmeden önce sonraki çağrı senkronizasyondan önce siliyordu) | Geçti |
| Kaynak silme başarısız | Aynı | Geçti |
| Tekrarlı etkinleştirme (10 açılış) | Tek veritabanı, aynı içerik, yetim yok | Geçti |
| v1 → v2 → v3 → SQLite uçtan uca | Yeniden anahtarlanan kayıt gelir, paylaşılan GUID karantinaya gider, epoch korunur | Geçti |
| Log: yarım kalmış son kare | Yok sayılır | Geçti |
| Log: sıfırla dolu kuyruk | Yok sayılır | Geçti |
| Log: checksum'ı tutmayan tam son kare | Kapalı başarısız, kaynak aynen kalır, `.migration-failed` yazılır | Geçti |
| Log: ortada hasarlı kare | Kapalı başarısız | Geçti |
| Eşzamanlı göç (iki isolate) | Phase 4 testi; tek doğrulanmış veritabanı | Geçti |

Yedekleme ve geri yüklemenin göçten sonra çalışması ayrı bir test değil. Tüm suite `--dart-define=DONDURMA_INDEXED_STORAGE=true` ile de koşuyor; bu koşuda yedekleme/geri yükleme testleri (`app_backup_test`, `restore_transaction_test`) SQLite arşivi üzerinde geçti. CI'da da `sqlite-verify.yml` → `test-sqlite` işi aynı koşuyu yapıyor.

## Bellek ve geçici disk

`tool/benchmarks/phase4_migration_bench_test.dart`, `BENCH_MODIFIED=<n>`. Ortam: host VM, JIT, NVMe. Tohumlama ve göç ayrı süreçlerde; maxRss yalnız göçün kendisini ölçer. Disk kullanımı göç sırasında 20 ms'de bir örneklenen dizin boyutudur. Ham veri: [`benchmarks/phase5/migration/`](benchmarks/phase5/migration/) (önce: `before-streaming/`).

| Kayıt | Log'da değişen | Kaynak | Veritabanı | Tepe RSS önce | Tepe RSS sonra | Süre önce | Süre sonra | Disk tepe (örnek) |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10k | 0 | 204 MB | 224 MB | 274 MB | 231 MB | 5,4 s | 5,6 s | 458 MB |
| 10k | 5k | 307 MB | 226 MB | 592 MB | 227 MB | 8,3 s | 11,1 s | 654 MB |
| 10k | 10k | 413 MB | 229 MB | 902 MB | 229 MB | 11,1 s | 16,7 s | 874 MB |
| 50k | 0 | 1.028 MB | 1.124 MB | 474 MB | 407 MB | 29,3 s | 29,7 s | 2,19 GB |
| 50k | 25k | 1.553 MB | 1.138 MB | 2.042 MB | 416 MB | 43,8 s | 60,6 s | 3,30 GB |
| 50k | 50k | 2.083 MB | 1.152 MB | 3.649 MB | 432 MB | 60,1 s | 92,3 s | 4,40 GB |

- Bellek artık değişen kayıt sayısıyla büyümüyor. Kalan ~230–430 MB süreç tabanı, SQLite önbelleği ve dokunulan anahtar kümeleridir (yalnız anahtarlar).
- Bedeli süre: doğrulama log'u iki kez akışla okur ve dokunulan kayıtları geçici dosyada günceller.
- Geçici disk tepe değeri yaklaşık kaynak + veritabanı. Geçici doğrulama dosyası örnekleme aralığında yakalanmamış olabilir; boş alan kontrolü onu da sayar (anlık görüntü + 2 × log).
- Ölçümler host'ta. Cihazda süre, depolama hızına göre birkaç kat uzun olabilir; bu sürede uygulama "arşiv güncelleniyor" der.

## Eşzamanlı göç CI hatası

Phase 4'te `087b7cd`'da bir CI koşusunda "two isolates migrating at once" testi ikinci isolate'te boş liste gördü. `bc46d80` bir yolu düzeltti (meşgul veritabanında etkinlik kontrolü beklemiyordu); hata yerelde yeniden üretilemedi.

Phase 5'te eski `_isActive` tamamen kaldırıldı. Sınıflandırıcı meşgul veritabanını artık `unavailable` sayar, hiçbir zaman `absent` saymaz. Kilit alındıktan sonra durum yeniden okunur ve `rename` yalnız `absent`'tan yapılır.

Bu değişiklikler o hatanın olası yollarını daraltır. Ancak CI'daki hatanın kök sebebi kanıtlanmadı; sonraki yeşil koşular bunu kanıtlamaz.

## Süreç öldürme

Sonuçlar [PHASE5-FINAL-REPORT.md](PHASE5-FINAL-REPORT.md) §17'de ve ham dosyalarda: `benchmarks/phase5/kill_loop_*`.
