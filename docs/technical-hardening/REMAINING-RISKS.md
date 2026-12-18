# Kalan riskler ve öneriler

[Teknik sağlamlaştırma dizini](README.md) · [Bulgular](FINDINGS.md) · [Phase 2 raporu](PHASE2-FINAL-REPORT.md)

## SQLite aktivasyonu sonrası (2026-12-18, güncel)

Ayrıntı: [SQLITE-ACTIVATION-REPORT.md](SQLITE-ACTIVATION-REPORT.md). SQLite Android, macOS, Linux ve Windows'ta varsayılan açık; iOS'ta kapalı (1.9.0+24).

1. **Mağaza yayını BLOCKED (TH-041).** `PLAY_SERVICE_ACCOUNT_JSON` ve 6 Apple/ASC secret'ı eksik. GitHub yayını mümkün.
2. **Apple fiziksel cihaz yok.**
   - iOS yalnızca Simulator'da çalıştı: izin kabul/ret, çevrimdışı okuma ve yedekleme denenmedi.
   - macOS yalnızca arm64 CI VM'de çalıştı; DMG'nin x86_64 dilimi çalıştırılmadı.
   - iOS'ta SQLite bu yüzden kapalı. Açmadan önce gerçek cihaz kabulü şart: göç, izin, çevrimdışı ve yedek.
3. **Windows yalnızca CI VM.** Kurulum paketi imzasız (SmartScreen), elle arayüz testi yok.
4. **Gerçek güç kaybı denenmedi.** Süreç öldürme (host 30/30, cihaz 3/3) ve hata enjeksiyonu var; güç kaybı eşdeğer değildir.
5. **Büyük arşivler.** 50K tam göç Linux'ta 28,4 s sürdü. Göç sonrası RSS 1125 MB, yeniden başlatmada tepe 1248 MB. Bu sürede arşiv "güncelleniyor" durumunda. Normal kullanıcı arşivleri bunun çok altında.
6. **Eski, SQLite'ı tanımayan sürüme dönüş güvenli değil.** Arşivi boş görür. Geri alma yalnızca ileriye uyumlu build ile (`=false`, aynı ya da yüksek versionCode).
7. **Widget:**
   - Satırlardaki zaman etiketleri ("now", "10m") İngilizce.
   - Category başlığına dokunmak kategori ekranını değil uygulamayı açar.
   - Seçicideki adlar sistem dilini izler; uygulama dilini değil.
8. **Yer imi durum etiketi** hızlı aç-kapa-aç ya da kayıt sürerken değiştirmede kısa süre "Could not save" gösterebilir. Makale ekranında da aynı (önceki rapordan, P3).
9. **Kilit adilliği** (FIFO değil) ve **Windows stale-lock yeniden denemesinin sınırı** (50 deneme): değişmedi.
10. **Ölçülmeyenler:** Android'de kaydırma kare süreleri ve uygulama disk boyutu. Tam metin ve görsel içeren makaleler hiçbir platformda göç üzerinden taşınarak denenmedi.
11. **OPML içe aktarma** yalnızca "aynı dosya çoğaltma yapmıyor" düzeyinde doğrulandı.
12. **Release workflow'u** `disabled_manually`. Merge'den sonra yeniden etkinleştirilmeli; artık yalnızca dispatch ile yayın yapıyor. Dry run imzalı APK'yi yüklemiyor. Depo herkese açık olduğundan daha önce yüklenen iki APK artifact'ı silindi.
13. **Göç kanıtı telefonda gözlenemez.** Telefonda yalnızca kullanıcıya görünen veri karşılaştırıldı. Kayıtların göçle geldiği masaüstü sürücüsü ve host testleriyle kanıtlandı.
14. **Mağaza versionCode'u bilinmiyor.** Play'deki en yüksek versionCode mağaza gönderiminden önce sahipçe doğrulanmalı (eski `v1.0.3-build-…` tag'leri).
15. **Journal kilitsiz okumada 100 ms bayatlık (önceden var, yalnızca Journal).** `currentEpoch()` Journal modunda, kilit meşgulken en fazla 100 ms eski önbellek görünümünü döndürebilir. Arka plan geçişinin sıfırlama sonrası yazmasını asıl engelleyen yaşam döngüsü biletidir (`publishInEra`); epoch kontrolü ikinci katman. SQLite modunda epoch doğrudan veritabanından okunur. 1.9.0 ile Android/masaüstü varsayılanı SQLite olduğundan etki alanı iOS ve geri dönüş (rollback) yapılarıdır.

## Final stabilization sonrası (2026-12-18)

Ayrıntı: [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md). Kapananlar:
- D-6 (iOS ilk açılış).
- Web'de geçici "Could not save".
- Windows stale-lock takılması.
- CI'da düşen journal ve read-rules testleri.

1. **Yayın BLOCKED (TH-041).** 7 store secret'ı eksik, üretim imzalı artifact yok. Değişmedi.
2. **Apple fiziksel cihaz yok.** macOS ve iOS yalnızca CI VM ve Simulator'da. iOS'ta izin kabul/ret, çevrimdışı okuma ve yedekleme NOT TESTED. SQLite'ı Apple'da açmadan önce gerçek cihazda release kabulü gerekiyor.
3. **D-3 widget cihazda geçti (Latest News).**
   - Category widget'ı denenmedi.
   - İki widget'ın listedeki etiketi aynı ("Dondurma (test)").
   - Widget başlığı Türkçe olarak sabit ("Son Eklenenler"). Uygulama İngilizce ya da İspanyolcayken de Türkçe görünüyor.
4. **Android bildirim izni:** Uygulama her açılışta izin istiyor (önceden de böyleydi). Android pencereyi bir kapatma ya da ilk retten sonra bir kez daha gösteriyor; ikinci retten sonra göstermiyor. Davranış değişikliği istenirse ayrı bir karar.
5. **Kilit adilliği:** `FileObservedArticlePersistence` ve `LifecycleMutex` yoklamalı ve FIFO değil. Aşırı rekabette bir yazım zaman aşımıyla başarısız olabilir (güvenli tarafta, veri bozulmaz). Uygulamada en fazla iki isolate yarışıyor. FIFO kilit öneri olarak kaldı.
6. **"fold equals in-order application on 20,000 random runs"** yük altında 30 sn bütçesinin 26,6–27,5 sn'sinde geçiyor.
7. **Web:** Chromium'da yalnızca yükleme ve çizim doğrulandı. Safari ve Edge denenmedi. CORS altında feed okuma denenmedi.
8. **Web etiket düzeltmesi Android'de NOT TESTED.** Düzeltmenin kanıtı Firefox ve birim testleri.
9. **Arama alanı** Türkçe `İ`/`ı` eşlemiyor (D-4 yalnızca anahtar kelime kuralları).
10. **Workflow tetikleyicileri:** Çözüldü. `branch-verify` ve `sqlite-verify` artık main push'unda ve main'e açılan PR'larda da çalışıyor (`c78996c`, `eb21b0f`).
11. **macOS arm64 runner kapasitesi:** Apple CI işleri sık sık "not acquired" ile iptal oluyor. Merge sonrası PR CI'ında da görülebilir.
12. **Windows stale-lock yeniden denemesi sınırlı** (50 deneme). Daha uzun süre açık kalan bir tanıtıcı, guard'ı 2 dk eski sayılana kadar yine takabilir. Hata bugünkü `main`'de de var.
13. **Yer imi durum etiketi (bağımsız inceleme, kısa süreli):**
   - **Yarış:** Aynı makale hızla aç-kapa-aç yapılırsa ya da geri yüklenen bir yer imi kayıt sürerken değiştirilirse, "Could not save" ikinci kayıt bitene kadar görünebilir. `_claimsInFlight` bir küme, sayaç değil.
   - **Makale ekranı:** Kaydı süren yer imini hemen açınca okuyucu şeridi yine "Could not save" gösteriyor. Bu değişikliğin dışında, önceden var.
   - Veri kaybı yok. Merge'ü engellemiyor.

## Son çapraz platform kabulü sonrası (2026-12-18)

Ayrıntı:
- [FINAL-CROSS-PLATFORM-ACCEPTANCE.md](FINAL-CROSS-PLATFORM-ACCEPTANCE.md)
- [D4-D5-RESOLUTION-REPORT.md](D4-D5-RESOLUTION-REPORT.md)
- [FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md)

D-4, D-5 ve D-3 düzeltildi. D-4 ve D-5 cihazda doğrulandı. D-3'te widget davranışı denenmedi.

1. **Yayın BLOCKED (TH-041).** 7 store secret'ı eksik, üretim imzalı artifact yok.
2. **Apple çalışma zamanı.** macOS ve iOS yalnız GitHub runner'larında, sonuç platform tablosunda. Fiziksel Apple cihazı yok. SQLite'ı Apple'da açmadan önce gerçek bir release kabulü gerekiyor.
3. **D-6 (iOS Simulator'da gözlendi):** ilk açılışta arayüz bildirim izni yanıtlanana kadar başlamıyor gibi görünüyor (`NotificationService.init` → `requestAlertPermission`). Neden doğrulanmadı, düzeltilmedi.
4. **D-3 widget davranışı NOT TESTED.** Düzeltme birim testiyle doğrulandı. Widget'ı ana ekrana ekleme, güncelleme ve dokunma sahibin cihazında elle denenmeli.
5. **Arama alanı** Türkçe `İ`/`ı` eşlemiyor (`toLowerCase`). D-4 yalnız anahtar kelime kurallarını kapsıyor.
6. **D-4 maliyeti:** Türkçe ve hiç eşleşmeyen iş yükünde düz kural eşlemesi +%32,5 (10.000 makalede +17,7 ms, JIT). EN +%1,3, ES +%0,9.
7. **Web:** geri yüklemeden hemen sonra yer imlerinde geçici "Could not save" etiketi. CORS altında feed okuma ve Chromium denenmedi.
8. **Windows** yalnız runner VM'inde; arayüz senaryoları, seçiciyle yedek ve Unicode veri yolu denenmedi.
9. **Fiziksel Android kapsamı tek cihaz.** Kesinti testleri force-stop ile yapıldı.
10. **Workflow tetikleyicileri:** `branch-verify` ve `sqlite-verify` yalnız feature dallarında tetikleniyor, main'e merge sonrası karar gerekiyor.

## Fiziksel cihaz hata düzeltme sprinti sonrası (2026-12-17)

Ayrıntı: [DEFECT-RESOLUTION-TASK.md](DEFECT-RESOLUTION-TASK.md). D-1 ve D-2 kapandı (gerçek cihazda doğrulandı).

1. **Yayın BLOCKED (TH-041).** Değişmedi: store secret'ları ve üretim imzalı artifact yok.
2. **D-4 (P3, açık):** anahtar kelime kurallarında Türkçe `İ`/`I` büyük-küçük harf eşleşmesi. `İstanbul`, `istanbul` ve hatta `İSTANBUL` kuralı `İSTANBUL …` başlığını gizlemiyor; `ILIK` kuralı `ılık`'ı eşleştirmiyor. Neden: kural `toLowerCase()` ile küçültülüp `caseSensitive: false` RegExp'e veriliyor; `İ` küçültülünce `i̇` (iki kod noktası) oluyor ve Dart'ın basit katlaması `İ`/`ı`'yı `i`/`I` ile eşlemiyor. Host oracle'ı ve cihaz aynı sonucu veriyor. Düzeltme Türkçe'ye özgü katlama kararı ister (yerel ayara göre mi, her zaman mı).
3. **D-5 (P3, UX, açık):** arama alanı açıkken sistem BACK tuşu aramayı kapatmak yerine uygulamadan çıkıyor (Activity yok edilir; uygulama verisi etkilenmez).
4. **D-3 (P3, yalnız kabul kimliği):** `.acceptance` son ekli test paketinde ana ekran widget'ları güncellenmiyor (`ClassNotFoundException`); mağaza kimliğinde ayrıca denenmeli.
5. **Fiziksel cihaz kapsamı tek cihaz:** Xiaomi Android 14 / HyperOS. Diğer üreticiler ve Android sürümleri denenmedi. Kesinti testleri force-stop ile yapıldı; güç kaybıyla eşdeğer değildir.
6. **Soğuk başlangıç** iki düzeltilmiş adayda da ilk kampanyadan ~50–75 ms (%4–6) yavaş ölçüldü; aynı yönde ve uzun ömürlü worker'ı olmayan Journal'da da görüldüğü için düzeltmeye bağlanmadı, nedeni kanıtlanmadı.
## Phase 5 sonrası (2026-12-12)

Öncelik sırasıyla. Ayrıntı: [PHASE5-FINAL-REPORT.md](PHASE5-FINAL-REPORT.md).

1. **Yayın BLOCKED (TH-041).** Store secret'ları ve üretim imzalı artifact yok. Değişmedi.
2. **Fiziksel cihaz kabulü yok.** Bütün Android ölçümleri emülatörde. Kabul derlemeleri ve liste hazır: [REAL-DEVICE-TEST-CHECKLIST.md](REAL-DEVICE-TEST-CHECKLIST.md).
3. **SQLite'ı üretimde açmak sahibin kararı.** Teknik engel bulunmadı, ama:
   - eski sürüme dönüş kayıpsız değil ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md));
   - göç cihazda büyük arşivlerde dakikalar sürebilir (host'ta 50k kayıt 30–92 s);
   - Windows ve macOS'ta SQLite yalnız CI testleri ve derlemeyle doğrulandı, uygulama çalıştırılmadı.
4. **Okur güncelliği garanti değil.** Bayatlamış görünümlü bir okur kilidi en fazla 50 ms bekler, alamazsa son commit edilmiş görünümünü döndürür. CPU açlığında (tek çekirdek + 3 meşgul döngü) adillik testi 20 koşunun 1'inde bu yüzden başarısız; CI'da bir kez görülen hata da bu imzayı taşıyor. Doğruluk etkilenmez: commit edilmemiş veri görülmez, okur bloklanmaz.
5. **Eşzamanlı göç CI hatasının kök sebebi kanıtlanmadı** (`087b7cd`). İlgili yollar daraltıldı, hata yeniden üretilemedi.
6. **Masaüstünde görünmez açılış hatası** (`runApp` öncesi): değişmedi.
7. **Ana ekran widget'ları kabul derlemesinin test kimliğinde güncellenmeyebilir;** mağaza kimliğinde ayrıca denenmeli.
8. **`_waitForRefresh` yardımcısı** hâlâ 20 ms'lik bir tahmine dayanıyor. Yük altında düşen 304 grubu düzeltildi; aynı yardımcıyı kullanan diğer testler yük altında aynı sebeple düşebilir.
9. **Yer imi kaldırma ile medya yazımı arasındaki mikro pencere:** kayıt okuma ile dosya yazımı arasında, kodla kapatılmadı. Yetim dosya sonraki temizlik taramasında silinir.

Phase 5'te kapananlar:
- TH-025, TH-026, TH-027;
- eşzamanlı Hive yazarlarının kapı penceresi;
- arka uç kimliği;
- desteklenmeyen veritabanının üstüne yazılması;
- göç belleği;
- worker'da bilinmeyen commit sonucunun kaybolması;
- bakım açlığı;
- sayfa yüklemedeki uzun kare;
- iki zamanlamaya bağlı test;
- restore testlerinin geç işlemi.

## Phase 2 listesi (tarihsel)

Phase 2 adayına göre güncel liste, öncelik sırasıyla. Phase 1'de burada olup Phase 2'de kapanan maddeler (TH-002 CI doğrulaması, TH-005 transaction, TH-012 atlanan testler, TH-021 polinom regex, TH-022, TH-023, TH-024 kilit düzeyi) çıkarıldı. Ayrıntıları [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) §6–7'de.

1. **Yayın BLOCKED (TH-041).** 7 store secret'ı eksik, üretim imzalı artifact yok. Giderme: [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md).
2. **Çalışma zamanı doğrulaması eksik.** Windows, macOS ve iOS yalnız CI'da derlendi, hiç çalıştırılmadı. Android'de uçtan uca akış (makale, tam metin, yer imi, yedek/restore, factory reset) emülatörde otomasyonla tamamlanamadı. Linux'ta ekran görüntüsü ve etkileşim yok.
3. **Storage (TH-020, [ADR-002](ADR-002-journaled-archive.md) ile büyük ölçüde kapandı).** Mutasyon 1.000 kayıtta 216 ms'den 1,27 ms'ye, UI donması 153 ms'den 1,6 ms'ye indi. Kalanlar:
   - **Phase 3:** kilitsiz okuyucuların geri alınan yazımı gösterip onaylanmış yazımı kaybettirebildiği bulundu ve düzeltildi; depolama mimarisi READY değil ([PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md)).
   - Bellek arşivle doğrusal: isolate başına 10k'da ~0,76 GB, 50k'da ~3,5 GB.
   - ~~Android'de 144–181 ms compaction/göç donması~~: kontrol deneyleriyle depolamadan değil, süreç açılışının ilk saniyesinden geldiği gösterildi.
   - 10k gerçekçi kayıtta compaction kilidi ~2,8 s, 50k'da ~16 s tutar (zaman aşımı 2 s). O pencerede arka plan yazımı `failed` döner ve yeniden dener; önbelleği olmayan okuyucular bekler.
   - Soğuk okumanın süresi değişmedi, yalnız UI isolate'inden çıktı.
   - Journal testleri Windows/macOS'ta yalnız CI'da koşar; Workmanager isolate'inde cihazda denenmedi.
   - Eski sürüme dönüşte arşiv boş görünür (v2 boşaltılır).
4. **Tek-örnek UX'i (TH-024 kalanı).**
   - Kilit alınamazsa (ör. yazılamayan dizin) uygulama yalnız bir log satırıyla exit 1 yapıyor; masaüstü simgesinden açılışta görünmüyor.
   - Windows'ta pencereyi öne getirme sabit başlığa (`FindWindowW`) dayanıyor; yerelleştirilmiş başlıkta pencere öne gelmeyebilir.
   - Hot restart'ta eski handle henüz serbest değilse uygulama ikinci örnek gibi çıkabilir (yalnız geliştirme).
5. **Bütçeli regex davranışı.** Karar gelene kadar kural "eşleşmiyor" sayılıyor: öğe önce görünüp sonra gizlenebilir, "only show" kuralı ise önce gizleyip sonra gösterir. Duraklatma yalnız o oturum için geçerli. Tek soğuk JIT geçişinde doğrudan yolda +%30 ölçüldü (ısınmışta fark yok, AOT ölçülmedi).
6. **Masaüstü odak.** Ctrl+F → Esc sonrası odak kabuktan çıkabilir; 0 genişlikli bağlı paneller Tab ile ulaşılabilir olabilir. Test edilmedi.
7. **Restore sınırları.**
   - Dayanıklılık Hive'ın yazma garantisi kadar; disk dolu durumu gerçek ortamda sınanmadı.
   - Geri alınan bir restore sırasında başlayan refresh'in cache'e yazdığı öğeler, abonelik olmadığı için sonraki refresh'te düşer.
   - Boyut sınırı yok (TH-031).
8. **Sınanmayan eşzamanlılık hücreleri.**
   - İki gerçek isolate'in aynı Hive kutusuna yazması.
   - Arka plan/UI devir yarışı (TH-026).
   - Yer imi kaldırma ile uçuştaki medya indirmesi.
   - Uygulama kapanışında flush (TH-025).
   - `_migrateHiveBoxes`.
9. **Lifecycle kalanları.** TH-027 (reset görsel cache'lerini temizlemiyor), TH-028 (duvar saatine dayalı kilit çalma), TH-029 (abonelik ekleme await sonrası reset kontrolü).
10. **Küçük düzeltmeler (LOW).** TH-033 (URL loglama), TH-034 (harici açma şeması), TH-032 (`version ≤ 0`, ikon değeri), TH-038.
11. **Yönlendirme atfı.** Henüz öğrenilmemiş bir yönlendirme adımının 429'u abonelik host'una yazılıyor. Makale ve medya istekleri otomatik yönlendirmede istenen host'a yazıyor (`http→https` ve çapraz host için).
12. **Format kapısı (TH-040).** Önceden var olan 36 dosya formatsız; ayrı ve yalnız-format bir commit ile düzeltilip CI'a eklenebilir.

## Ölçülemeyenler

UI kare P95/P99 ve janky frame, uygulama düzeyinde CPU yüzdesi, cihazda arama ve çevrimdışı makale açılış gecikmesi, batarya ölçülmedi. Değer uydurulmadı.
