# Geri yükleme bütünlük raporu (Phase 4 B)

[Teknik sağlamlaştırma dizini](README.md) · [Doğruluk matrisi](FINAL-CORRECTNESS-MATRIX.md)

Kapsam: `lib/services/restore_journal.dart`, `lib/services/restore_coordinator.dart`, `lib/services/app_backup.dart`, `lib/screens/restore_recovery_screen.dart`, `lib/main.dart`. Commit `5f1d5d3`, test düzeltmeleri `faa5b78`. Dal: `feat/technical-hardening`.

## B.1 Kurtarma başarısız olursa

Önce: açılışta yarım kalmış bir geri yükleme geri alınamazsa uygulama normal açılıyor ve yarı geri yüklenmiş veriye yazıyordu. Sonraki başarılı bir geri alma, bu arada yazılanları silerdi.

Şimdi `RestoreJournal.recover()` açık bir durum döndürür:

| Durum | Açılışı engeller mi | Kullanıcıya |
|---|---|---|
| `none` / `completed` | Hayır | Normal açılış |
| `pending` | — | `recover()` bunu döndürmez. UI dışı isolate'ler (`RestoreJournal.status`) için: kayıt varken geri yüklenen anahtarlara dokunmazlar |
| `failed` (geri alma hata verdi) | Evet | Yalnız "Yeniden dene" |
| `corrupted` (kayıt okunamıyor) | Evet | "Yeniden dene" ve onaylı "Mevcut veriyi tut" |
| `unsupported` (başka sürümün kaydı) | Evet | Aynı |
| `storageUnavailable` | Evet | Yalnız açıklama |

Engelleyen bir durumda `main.dart` uygulamayı yazılabilir başlatmaz, küçük bir kurtarma ekranı gösterir (`showRestoreRecovery`). Başarılı bir yeniden denemede uygulama aynı süreçte açılır (`startAppAfterRecovery`).

Uygulama içi geri yüklemede adım hatası **ve** ardından iki geri alma denemesi de başarısız olursa sonuç düz bir hata değil `RestoreUnresolved` olur. Ayarlar ekranı bu durumda kurtarma ekranına geçer.

## B.2 Bozuk geri yükleme kaydı

Önce: okunamayan kayıt **siliniyordu** ve uygulama olası yarım veriyle açılıyordu. Şimdi:

- Kayıt olduğu gibi tutulur, `corrupted` raporlanır, üzerinde işlem yapılmaz. Geri alma `RestoreJournalUnreadable` fırlatır ve kayda dokunmaz.
- Yalnız kullanıcının açık onayıyla (`setAsideUnreadable`) kayıt kenara konur: `restoreJournalQuarantine.<UTC mikrosaniye>` anahtarına taşınır, **silinmez**.

## B.3 Geri yüklemenin yalıtımı

`RestoreCoordinator.run(quiesce, body)`: geri yükleme sürerken süreç içinde çakışan işler başlamaz.

- `FeedProvider.refreshAll`, `clearCache`, `factoryReset` ve yer imi değiştirme, geri yükleme sürerken reddedilir.
- Başlamadan önce `quiesceForRestore` süren yenilemenin bitmesini bekler.

Sınır: yalıtım **süreç içidir**. Android arka plan isolate'i ayrı süreçtir; onunla ilişki Phase 3'teki depolama sahipliği (`StorageOwner`) ve yaşam döngüsü kapısına dayanır. Bunun için ayrı bir çapraz-süreç testi yazılmadı.

## Testler

| Test | Ne kanıtlar |
|---|---|
| `restore_transaction_test.dart` (12 test) | Tamamlanan geri yükleme; geçersiz belge hiçbir şey yazmaz; çözülmemiş kayıt üstüne başlamaz; bozuk kayıt korunur; başka sürüm kaydı; başarısız geri alma ve yeniden deneme; `RestoreUnresolved`; B.3 yalıtımı; **gerçek süreç öldürme** sonrası açılışta geri alma |
| `restore_recovery_screen_test.dart` (3 widget testi) | Ekranın her durumdaki seçenekleri |
| `settings_clear_cache_test.dart` | Geri yükleme sürerken önbellek temizleme reddi |

Tekrar: `restore_transaction_test` 20 koşuda 19/20 geçti. Tek başarısızlık teardown'da "Directory not empty" idi (CI Linux'ta da iki kez görüldü). Sebep: `stop()` sonrasında hâlâ biten bir iş, kayıt dosyasının kilit dizinini (`arc.json.lock.guard`) silme sırasında yeniden yaratıyor. Yerelde 1/15 yeniden üretildi. Teardown'a yalnız temizlik için sınırlı bir yeniden deneme eklendi (20 × 25 ms); hiçbir doğrulama değişmedi. Bu işin kaynağı tek tek belirlenmedi.

## Mutasyon notu

`factoryReset` korumasının kaldırılması bu düzenekte gözlemlenemiyor: sıfırlama, düzenekte veriyi silmeden önce başka bir sebeple hata veriyor. Bu koruma **yalnız kod incelemesiyle** doğrulandı.

## Kalan sınırlar

- Kurtarma ekranı yalnız widget testinde ve Linux'ta denendi. Android emülatörde ya da cihazda bozuk kayıtla açılış elle denenmedi.
- `storageUnavailable` durumunda ekran yalnız açıklama gösterir; kullanıcının yapabileceği bir şey yok (depolama erişilemez).
