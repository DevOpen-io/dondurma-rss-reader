# Yaşam döngüsü kabulü (Phase 5 D)

[Teknik sağlamlaştırma dizini](README.md) · [Phase 5 raporu](PHASE5-FINAL-REPORT.md) · [Kalan riskler](REMAINING-RISKS.md)

Phase 4'ün incelenmeden bıraktığı altı yaşam döngüsü maddesi ve görevin ek istekleri. Her madde için önce yeniden üretme denendi; değişiklik yalnız yeniden üretilen hatada yapıldı. Commit'ler `feat/technical-hardening` üzerinde; `feat/indexed-storage` hepsini içerir.

## Özet

| Madde | Durum | Kanıt | Commit |
|---|---|---|---|
| TH-025 kapanışta bekleyen yazımlar | **Düzeltildi** (kod okuma ile bulundu, test sırayı doğruluyor) | `storage_owner_test` "on detach the last writes land while the app still owns storage" | `fa42988` |
| TH-026 ön/arka plan sahiplik devri | **Yeniden üretildi, düzeltildi** | `storage_owner_test` "an app too busy to answer in time…" düzeltmeden önce `false` döndü | `fa42988` |
| Eşzamanlı Hive yazarları | **Yeniden üretildi, düzeltildi** (kapı beklemesi penceresi) | `background_publish_owner_test`; içteki kontrol kaldırılınca başarısız | `6b4d70c` |
| Medya indirilirken yer imi kaldırma | **Yeniden üretilemedi**; koruma testle sabitlendi | `s3_preparation_engine_test` "a bookmark removed during its media download…" + kontrol testi; korumalar kaldırılınca başarısız | `8191929` |
| Bekleyen sıfırlamayla toparlanan yaşam döngüsü kapısı | **Hata yok**; davranış testle sabitlendi | `app_reset_recovery_test` "a gate that opens late over a pending reset…" | `bfbae47` |
| Fabrika ayarı kurtarması | **Hata yok** (mevcut testler + yukarıdaki); TH-027 görsel önbellek eksiği düzeltildi | `app_reset_recovery_test`, `image_cache_reset_test` | `7a641bf` |
| Restore testlerinden sonra kilit dizinini yeniden yaratan geç işlem | **Kök sebep bulundu, düzeltildi**; teardown yeniden denemesi kaldırıldı | 20/20; teardown'da etkin kilit çağrısı yok (önce her koşuda vardı) | `8257b18` |
| WorkManager etkinken restore | **İnceleme**: aşağıda | — | — |

## Ayrıntılar

### TH-026: meşgul uygulamanın yanında yazmak

- WorkManager görevi, uygulamanın UI isolate'ine geçişi devretmeye çalışır.
- UI isolate'i 3 saniyelik onay süresinde yanıt vermezse, görev UI'nin adını kayıttan siliyor ve geçişi kendisi çalıştırıyordu. O sırada uygulama canlıysa iki isolate aynı Hive kutularına yazar; Hive her isolate'e ayrı yazma konumu tuttuğu için kutu bozulur.
- Test, UI isolate'ini onay süresinden uzun meşgul edip görevin geçişi kendisi çalıştırdığını gösterdi.
- Düzeltme:
  - Görev, meşgul bir uygulamayla ölmüş bir uygulamayı ayırt edemez; bu yüzden onay gelmezse geçişi atlar.
  - Uygulama geç isteğe ulaştığında adını yeniden kaydeder.
  - Ölmüş bir uygulama yalnız bir geçişe (15 dakika) mal olur.
- "Kayıtsız ölmüş uygulama" testi buna göre güncellendi: önce bir geçiş atlanıyor, sonraki geçiş görevde çalışıyor.

### Eşzamanlı Hive yazarları: kapı penceresi

- Arka plan geçişi "uygulama geldi mi?" kontrolünü yaşam döngüsü kapısını beklemeden önce yapıyordu.
- Kapının kilit süresi (10 s) uygulamanın görevi bekleme süresiyle (10 s) aynı. Kapıyı bekleyen bir yazım, uygulama kutuları açtığı anda başlayabilirdi.
- Kontrol artık kapı alındıktan sonra bir kez daha yapılıyor.
- Kalan pencere: kontrol ile yazımın kendisi arasındaki eşzamanlı (senkron) bölüm. Kapının içinde, milisaniyenin altında.

### TH-025

`detached` olayında UI depolama sahipliğini bırakıyor, toplu okundu işaretlerini ondan sonra yazıyordu. `StorageOwner.releaseUiAfter` önce yazar, sonra bırakır; yazım başarısız olsa da bırakır.

### Geç işlem (restore testleri)

`stop()` sonrası iz alındı: her koşuda kayıt deposunun kilidini hâlâ isteyen çağrılar vardı. Kaynakları:
1. `BookmarkProvider` kurucusunun başlattığı kayıtlı yer imlerini yeniden kaydetme. Hazırlama kuyruğuna girmeden önce depoyu okuyor.
2. Yer imi kaldırılınca, şerit yazıldıktan sonra kuyruğa giren temizlik taraması.
3. Önbellek yazımından sonra başlayan durum yenilemesi. Bu, sağlayıcı kapandıktan sonra da depoyu okuyordu.

`BookmarkProvider.idle` ilk ikisini, `FeedProvider.idle` üçüncüsünü bekler. Durum yenilemesi kapanmış sağlayıcıda depoyu okumaz. Phase 4'te eklenen sınırlı silme yeniden denemesi kaldırıldı.

Uygulamada etkisi: bunlar bellekte takip edilmeyen işlerdi. Restore koordinasyonu (`RestoreCoordinator`) zaten yeni işleri reddettiği için veri bozulması gösterilmedi; asıl sorun testlerin kesin sonla bitememesiydi.

### WorkManager etkinken restore

Restore uygulamanın UI isolate'inde koşar; uygulama canlıyken WorkManager geçişleri bu isolate'e devredilir ve restore sırasında `RestoreCoordinator.active` yenilemeleri reddeder. Görev kendi isolate'inde ancak uygulama yokken koşar. TH-026 düzeltmesinden sonra uygulama yanıt vermese de koşmaz.

Kalan tek örtüşme penceresi: uygulama açılmadan önce başlamış bir geçiş. Uygulama bunu 10 saniyeye kadar bekler; geçiş uygulamayı görünce yazmayı bırakır (kapı sonrası kontrol dahil). Ayrıca geçiş başında `RestoreJournal.pending` görürse hiç okumaz.

Süreçler arası (iki ayrı süreç) bir senaryo Android'de bu uygulamada yok: WorkManager aynı süreçte koşar. Cihazda doğrulanmadı.

### Bekleyen sıfırlama + geç açılan kapı

Kapı açılışta açılamazsa (`UnavailableLifecycleGate`), sonra oturum içinde açılsa bile bekleyen sıfırlama o oturumda tamamlanmaz: her yeni iş `LifecycleResetPending` ile reddedilir. Bir sonraki açılış, kutular okunmadan önce sıfırlamayı bitirir.

Kullanıcı açısından: sıfırlama istenmiş veriler o oturumun sonuna kadar ekranda görünür ama yeni yayın almaz. Bu, oturum içinde silip bellekteki sağlayıcıları yeniden yüklemekten daha güvenli bulundu; davranış değiştirilmedi.

## Kanıtlanmış sınırlar ve deneysel sonuçlar

| İddia | Tür |
|---|---|
| Uygulama canlıyken (yanıt verse de vermese de) görev geçişi kendi isolate'inde çalıştırmaz | Kodla sınırlı (adı kayıtlı olduğu sürece) |
| Uygulama göründükten sonra görev yeni yayın başlatmaz | Kodla sınırlı (kapı öncesi ve sonrası kontrol) |
| Uygulama, açılmadan önce başlamış bir geçişi en fazla 10 s bekler | Kodla sınırlı |
| Yer imi kaldırma ile indirme yarışında yetim dosya kalmaz | Deneysel (test penceresi); kayıt okuma ile `put` arasındaki eşzamanlı mikro pencere kodla kapatılmadı, sonraki temizlik taraması yetimi siler |
