# Son doğruluk matrisi (Phase 4)

[Teknik sağlamlaştırma dizini](README.md) · [Phase 4 son rapor](PHASE4-FINAL-REPORT.md)

Durum: **FIXED** düzeltildi ve testle kanıtlandı · **FIXED (CI)** düzeltildi, yalnız CI derlemesi/testi · **DOCUMENTED** yeniden üretildi ya da incelendi, düzeltilmedi · **NOT REPRODUCED** · **NOT INVESTIGATED** bu fazda incelenmedi.

"Önce başarısız" sütunu: test, düzeltmeden önce (ya da düzeltme geri alınınca) başarısız oldu mu.

## Dal `feat/technical-hardening`

| Konu | Durum | Commit | Kanıt | Önce başarısız | Tekrar |
|---|---|---|---|---|---|
| A.3 Tam ama checksum'ı bozuk çerçeve sessizce kesiliyordu | FIXED | `f5c81c1` | `journal_recovery_test` | Evet | 20/20 |
| A.3 Başlık / nesil boşluğu / eksik snapshot | FIXED | `f5c81c1` | Aynı dosya, satır başına test | Evet | 20/20 |
| A.3 `wipeAll` ortasında kesilme | FIXED | `f5c81c1` | `_CutPublish` testi | Evet | 20/20 |
| A.3 Gerçek SIGKILL altında onaylı yazım kaybı | Kayıp yok | `f5c81c1`; yeniden `26d4cc9` | 20 tur, 5.488 onay; son kodda 20 tur, 5.989 onay; 0 kayıp | — | 20/20 + 20/20 tur |
| A.1 Yazar akışı okuru aç bırakıyor | FIXED, yük altında NOT VERIFIED | `f5c81c1`, `e908ac3` | `journal_visibility_test` adillik testi | Mutasyonla 8/10 ve 2/10 (`f5c81c1` kısmı); `e908ac3` için önce-başarısız kanıtı yok | Yerel 20/20 ve 60 yük koşusu; CI'da `26d4cc9`'de 1 başarısızlık |
| A.2 `unknown` başarı sayılıyor mu | Sayılmıyor | önceki faz | `membership_write_failure_test` | — | — |
| A.2 Toplu yer imi içe aktarmada `unknown` yeniden denenmiyor | DOCUMENTED | — | Kod incelemesi | — | — |
| B.1 Başarısız kurtarmada uygulama yazılabilir açılıyordu | FIXED | `5f1d5d3` | `restore_transaction_test`, `restore_recovery_screen_test` | Evet | 20/20 (teardown düzeltmesinden sonra) |
| B.2 Bozuk geri yükleme kaydı siliniyordu | FIXED | `5f1d5d3` | "an unreadable journal is kept…" | Evet | 20/20 |
| B.3 Geri yükleme sırasında yenileme / temizleme / sıfırlama | FIXED (süreç içi) | `5f1d5d3` | "nothing incompatible runs during a restore" | Evet; `factoryReset` yalnız kod incelemesi | 20/20 |
| C.1 Uzunluk + hash ile karar paylaşımı | FIXED | `f92ee6e` | `regex_correctness_test` | Evet (çakışan metinler) | 20/20 |
| C.2 Geçici sonuçla karar | FIXED | `f92ee6e` | Aynı dosya | Evet | 20/20 |
| C.3 Sınırsız kuyruk / önbellek | FIXED | `f92ee6e` | Aynı dosya | — | 20/20 |
| C.4 Worker başlamıyor / yanıt vermiyor / ölüyor | FIXED | `f92ee6e` | Aynı dosya | Evet | 20/20 |
| C.5 Felaket geri izleme UI'ı donduruyor | FIXED | `f92ee6e` | Bench: TR 131 → 11 ms | — | tek koşu |
| TH-029 Abonelik ekleme sıfırlamadan sonra iniyordu | FIXED | `5a64d18` | `rss_lifecycle_regression_test` (`_PausingClaims`) | Evet | — |
| H Hive liste anlık görüntüsü büyümesi | FIXED | `15f5dbf` | `feed_snapshot_write_test`, bench 100 döngü | — | 20/20 |
| H gerilemesi: anlık görüntü yazımı ile temizleme yarışı | FIXED | `5ab047e` | "a clear during an in-flight write…" | Evet (serileştirme kaldırılınca) | 20/20 |
| L Apple gizlilik bildirimi | FIXED (CI) | `e032ec4` | CI: bildirim `Runner.app` ve macOS paketinde | — | — |
| D Ctrl+F → Esc sonrası kısayollar çalışmıyor | FIXED | `844f248` | `desktop_nav_selection_test` | Evet | 20/20 dosya |
| D gerilemesi: arama odaklıyken Focus Read Mode → Esc çalışmıyor (`844f248`'in yol açtığı) | FIXED | `1ee542d` | "search focused, Focus Read Mode by mouse, Escape…" | Evet | 20/20 dosya |
| D Gizli paneller Tab ile odak alıyor | FIXED | `844f248` | Aynı dosya | Evet | 20/20 dosya |
| D Windows yerelleştirilmiş başlıkta pencere bulunamıyor | CHANGED, NOT VERIFIED | `26d4cc9` | Kod incelemesi; yalnız CI derlemesi; yeniden üretilmedi, Windows'ta çalıştırılmadı | Hayır (test yok) | — |
| D Masaüstü açılış hatası görünmez | DOCUMENTED | — | `main()` Hive açılışında hata yakalamıyor; `runApp` öncesi hata pencereyi boş bırakır | — | — |
| D Kurtarılmış yaşam döngüsü kapısı + bekleyen sıfırlama | NOT INVESTIGATED | — | — | — | — |
| D Ön plan / arka plan Hive devri (TH-026) | NOT INVESTIGATED | — | — | — | — |
| D Kapanışta kalıcılık (TH-025) | NOT INVESTIGATED | — | — | — | — |
| D Medya indirilirken yer imi kaldırma | NOT INVESTIGATED | — | — | — | — |
| D Eşzamanlı Hive yazarları | NOT INVESTIGATED | — | — | — | — |
| D Fabrika ayarına dönüş kurtarması | NOT INVESTIGATED | — | — | — | — |
| CI: geri yükleme testi teardown'ı "Directory not empty" | FIXED (test) | `faa5b78` | Yerelde 1/15 → 0/20 | Evet | 20/20 |

## Dal `feat/indexed-storage`

| Konu | Durum | Commit | Kanıt | Tekrar |
|---|---|---|---|---|
| Journal ve SQLite aynı sözleşme | FIXED | `f8057c8` | `storage_contract_test`, 22 test, iki arka uç | 20/20 |
| Göç: akışla okuma, doğrulama, atomik etkinleştirme | FIXED | `47f8a79` | `indexed_migration_test`, 11 test | 20/20 |
| Göç sırasında gerçek SIGKILL | Veri kaybı yok | `47f8a79`; yeniden son indeksli başlıkta | 20 tur ([ham](benchmarks/phase4/migration_kill_loop_20_rounds.txt)); son başlıkta yine 20 tur | 20/20 + 20/20 tur |
| Apple'da sistem SQLite | FIXED (CI) | `deba4df` | iOS ve macOS CI derlemesi | — |
| Drift prototipi CI analizini bozuyordu | FIXED | `039b2b3` | `analysis_options.yaml` dışlaması | — |
| FTS5 değerlendirmesi | Değerlendirme (özellik yok) | `becabe4` | Dart'ta küçük harfe çevrilmiş metin + trigram: karşılaştırılabilen 15/15 sorguda birebir aynı sonuç, 1 sorgu (2 karakter) kapsam dışı | tek koşu |
| CI: iki isolate aynı anda göç ederken ikincisi boş liste gördü (`087b7cd`, bir kez) | Bir yolu FIXED; CI yolu kanıtlanmadı | `bc46d80` | Etkinlik kontrolü meşgul veritabanında beklemeden başarısız oluyordu; yeni test önce başarısız. CI hatası yerelde üretilemedi | `indexed_migration_test` 20/20 |
| Bayrak | Kapalı | — | `DONDURMA_INDEXED_STORAGE` varsayılan `false` | — |

Belgeler: [ADR-003](ADR-003-indexed-storage.md), [karşılaştırma](INDEXED-STORAGE-COMPARISON.md), [göç doğrulaması](STORAGE-MIGRATION-VERIFICATION.md) yalnız `feat/indexed-storage` dalında.
