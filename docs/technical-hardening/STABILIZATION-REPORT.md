# Final release stabilization raporu

Tarih: 2026-12-18. Görev: [FINAL-STABILIZATION-TASK.md](FINAL-STABILIZATION-TASK.md). Platform hükümleri: [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md). Kanıtlar repo dışında, `~/dondurma-acceptance/stabilization/` altında.

Merge, sürüm artışı, tag, release ve mağaza gönderimi yapılmadı.

## Commit'ler

| dal | başlangıç | son kod |
|---|---|---|
| `feat/technical-hardening` | `8995e16` | `6d7af6f` |
| `feat/indexed-storage` | `5d3e7a1` | `e92b530` (hardening'in tamamını içeriyor) |
| `main` | `36636e6` | değişmedi |

| commit | ne |
|---|---|
| `79b891c` | D-6: ilk açılış bildirim izni cevabını beklemiyor |
| `d12b102` | Web: geri yüklenen yer imleri kaydolurken "Could not save" göstermiyor |
| `f935e62` | `read_rules_test`: tearDown'dan önce yazımlar bekleniyor |
| `53325a9`, `1796b78`, `ec710d7` | Journal testleri: olay senkronizasyonu, daha az dayanıklı append |
| `99812c5` | Stale-lock testinin hata mesajı denemeyi ve kalan kilit dosyalarını söylüyor |
| `6d7af6f` | Windows: stale-lock kurtarması guard işaretçisi okunurken takılmıyor |
| `863ef6f`, `f6cfb53` (indexed) | CI: iOS Simulator senaryoları (izin cevapsız), macOS'ta otomatik "Allow" yok, dispatch ile 20x tekrar işi |

Uygulama kodundaki değişiklikler: `notification_service.dart`, `bookmark_provider.dart`, `feed_provider.dart`, `feed_list_item.dart`, `observed_article_persistence_io.dart`.

## Düzeltilen hatalar ve kök nedenler

### D-6: iOS ilk açılış bildirim izni penceresinde bekliyordu

- **Kök neden (kaynakta doğrulandı):** `flutter_local_notifications` 22.3.0'ın iOS (`FlutterLocalNotificationsPlugin.m`) ve macOS (`FlutterLocalNotificationsPlugin.swift`) `initialize` metodu, Darwin ayarları izin isterse cevabı yalnızca `requestAuthorizationWithOptions` completion handler'ından döndürüyor. O handler da kullanıcı pencereye cevap verince çağrılıyor. `main.dart` `_startApp()` içinde `NotificationService.init()`'i `runApp`'ten önce bekliyor. Cevapsız pencere uygulamayı açılış ekranında tutuyor, depolama ve göç hiç başlamıyordu.
- **Çalışma zamanı kanıtı:**
  - Önce (run 50158741365, `5d3e7a1`): yalnızca açılış ekranı ve izin penceresi; "database not activated with 1000 records".
  - Sonra (run 50235800808, `863ef6f`): pencere hâlâ cevapsızken arayüz arkada çizili; 1K göç 14,0 s, 5K göç 15,4 s içinde etkin, `integrity_check ok`.
- **Düzeltme:** Darwin ayarları `initialize` sırasında izin istemiyor. İzin, `main`'in açılıştan sonra beklemeden çağırdığı `requestPermission()` ile tek kez isteniyor. Bu yol artık macOS'u da kapsıyor; macOS'un tek izin isteği önceden `initialize` içindeydi. Sistem, karar verilmiş bir izni yeniden sormuyor; mevcut tercih korunuyor.
- **Test:** `test/notification_startup_test.dart`.
  - Önce: dört test, her biri tek başına çalıştırıldı, hepsi kırmızı. Bunlardan biri "macOS dalı olmadan" denemesiydi.
  - Sonra: 3/3 geçti.
- **macOS:** Düzeltmeden önceki macOS runtime run'ında (50158741365, `5d3e7a1`) uygulama penceresi siyahtı; arayüz hiç çizilmemişti. Göç kontrolleri yine de geçmişti. Sonra (50260919711, `e92b530`) arayüz normal açılıyor. D-6 macOS'u da etkiliyordu; önceki turun macOS "çalışma zamanı geçti" sonucu arayüzü kapsamıyordu.
- **Android:** Android `initialize` izin istemiyordu; Android kod yolu değişmedi. Cihazdaki sonuçlar aşağıda.

### Web: geri yüklemeden sonra geçici "Could not save"

- **Kök neden:**
  - `restoreBookmarks` yer imlerini bellekte hemen ekliyor. Kalıcı kayıtlarını ise restore commit'inden sonra tek tek yazıyor; `claimVersion`'ı en sonda artırıyor.
  - Bu arada durum haritası "yüklendi" ama yeni kayıtları içermiyor. Satır "kaydedilemedi" gösteriyordu.
  - Web'de 1000 yer iminde bu pencere 6–24 saniye sürdü. Tek bir yer imi değiştirmede de kısa bir pencere vardı.
- **Veri kaybı yok:** kayıtlar yazılıyor, yenilemeden sonra satırlar etiketsiz.
- **Düzeltme:** kaydı süren yer imleri ayrı izleniyor. "Kaydedilemedi" ancak şu iki koşulla kesinleşiyor:
  - kayıt artık sürmüyor;
  - harita son başarılı claim'den sonra yeniden okunmuş.
- **Gerçek hata görünür kalıyor:** geri alınan restore ya da yazılamayan kayıt yine "Could not save" gösteriyor (test).
- **Test:** `rss_lifecycle_regression_test.dart`, önce 0/2, sonra 2/2.
- **Firefox:** Önce, onaydan sonra 6,3–24,1 sn her karede vardı. Sonra, 6,4–37,7 sn hiçbir karede yok (OCR, yaklaşık 2,2 sn aralıkla).
- **Android: NOT TESTED.** Cihazdaki yoklama, aynı 1000 yer imini ikinci kez geri yükledikten sonra yapıldı. `restoreBookmarks` zaten var olan yer imlerini atladığı için hiçbir kayıt yeniden yazılmadı; yoklama bir şey kanıtlamıyor. Düzeltmeden önce Android'de yoklama yapılmadı.

### Windows: stale-lock kurtarması rekabette takılıyordu (önceden vardı, main'de de var)

- **Bulgu:** Dispatch ile çalışan 20x tekrar işi, "stale-lock recovery keeps 400 contending actions exclusive" testini Windows'ta ilk kez çalıştırdı: 0/20 (run 50251831929). Bu test önceden yalnızca Linux'ta çalışıyordu.
- **Tanı (`99812c5`, run 50257386800):** Her seferinde ilk denemede dört yarışmacı da kilidi alamadı. Eski kilit dosyası silinmişti ama yayımlanan guard dizininde **taze bir sahip işaretçisi** kalmıştı.
- **Kök neden:**
  - `_recoverStaleGuard` guard'ın işaretçisini guard'ı tutmadan okuyor.
  - Windows açık bir dosyanın silinmesini reddediyor; `_removeGuardOwner` bu reddi yutuyordu.
  - Sahip taze işaretçisini geride bıraktı. `staleLockAge`'den (2 dk) genç bir guard çalınamadığı için bütün yazarlar 2 sn'de zaman aşımına düştü.
  - Sonuç güvenli tarafta: kilit hiç ihlal edilmedi, veri bozulmadı. POSIX açık dosyayı silebildiği için Linux ve macOS'ta görülmedi.
- **Düzeltme:** Yalnızca Windows'ta, işaretçi silinirken paylaşım ihlali (32) ya da erişim reddi (5) gelirse kısa ve sınırlı yeniden deneme yapılıyor (50 deneme). Diğer her sonuç aynı.
- **Kanıt:**
  - Windows'ta 0/20 → 20/20 (run 50260919711).
  - Normal Windows CI işi testi artık her build'de çalıştırıyor (run 50260151689 ✅).
- **Kullanıcı etkisi (düzeltmeden önce):** Aynı dosyada rekabet varken, 2 dk dolana kadar o deponun yazımları zaman aşımıyla başarısız olurdu (güvenli tarafta). Windows'ta arka plan worker'ı yok. Gerçek çağrı yerlerinde aynı dosyaya kaç yarışmacının düştüğü tek tek doğrulanmadı.
- **Sınır:** Yeniden deneme 50 denemeyle sınırlı. Bir tanıtıcı bundan uzun açık kalırsa işaretçi yine geride kalabilir ve guard 2 dk sonra eski sayılır.
- **main:** Hata bugünkü `main`'de de var; merge bunu düzeltiyor.

### CI'da düşen testler

| test | sınıf | kanıt | değişiklik |
|---|---|---|---|
| `journal_visibility_test` "a stream of writers does not starve a reader" (macOS) | Disk gecikmesine bağlı zamanlama; bayat okuma değil | Tek bir append'e 80 ms gecikme eklenince 3/3 aynı imza. Warm okuyucu 50 ms bekleyip son commit edilmiş görünümle cevap veriyor (`article_record_store.dart:524-538`, tasarım gereği) | Yazarın kilidi, test okuyucunun beklediğini görünce bırakılıyor (`waitingReaders`, `@visibleForTesting`). Akış 600 yerine 100 yazar. Assertion'lar aynı |
| `journal_fold_test` "a reader catches up…" ve `journal_maintenance_test` "compaction without room…" (Windows) | Altyapı: yavaş runner diski × fsync sayısı | Yerelde CPU ve disk yükü altında eski fold testi 3/3 zaman aşımı | Aynı byte eşiklerine 1.540 yerine 340, yaklaşık 1.030 yerine yaklaşık 130 append ile ulaşılıyor. Assertion'lar ve işlem karışımı aynı |
| `read_rules_test` "mark-read rules…" (Linux) | Test temizliği: kuyruktaki yazımlar beklenmeden dizin siliniyordu | "Directory not empty", `tearDown` | `flushReadStates()`, `dispose()`, `await idle` (ikinci testte `6451096` ile yapılan aynı düzeltme) |
| `release_readiness_regression_test` stale-lock (Linux, `c2e364e`) | Yerelde yeniden üretilemedi | Yüksüz ve yüklü 20/20; Windows bulgusu ayrı bir neden | Yukarıdaki Windows düzeltmesi |
| `lifecycle_coordinator_test` "four real isolates…" (Linux, `c2e364e`) | Yük altında liveness; güvenlik tuttu | Yüksüz ve yüklü 20/20 | Yok |

**Testlerdeki iş yükü azaltmaları:** Visibility testinde 600 → 100 yazar, fold ve maintenance testlerinde 1.540 → 340 ve yaklaşık 1.030 → yaklaşık 130 append. Bu azaltmalar mutasyon denetimiyle gerekçelendirildi; testler hâlâ hatayı yakalıyor:
- Üretimdeki okuyucuya yol verme adımı (`yieldTo`) kaldırılınca visibility testi 3/3 düşüyor; 600 ve 100 yazarla ayrı ayrı denendi.
- Fold delta'sı uygulanmayınca, compaction backoff'u kaldırılınca ya da tekrar hiç denenmeyince testler düşüyor.

Hiçbir assertion gevşetilmedi, skip ya da timeout artışı yok.

## Tekrarlı çalıştırmalar

| test | yerel (Linux, disk) | CI 20x Linux | CI 20x Windows | CI 20x macOS |
|---|---|---|---|---|
| visibility "stream of writers" | 20/20 yüksüz, 20/20 yüklü | 20/20 | 20/20 | 20/20 |
| fold "reader catches up" | 20/20, 20/20 | 20/20 | 20/20 | 20/20 |
| maintenance "compaction without room" | 20/20, 20/20 | 20/20 | 20/20 | 20/20 |
| release_readiness stale-lock | 20/20, 20/20 | 20/20 | **0/20 → 20/20** | 20/20 |
| lifecycle_coordinator "four real isolates" | 20/20, 20/20 | 20/20 | 20/20 | 20/20 |
| read_rules "mark-read rules" | 20/20 yüklü (önce), 20/20 dosya (sonra) | 20/20 | 20/20 | 20/20 |

CI tekrarları run 50260919711'de (`e92b530`) yapıldı. Windows'taki 0/20 run 50251831929'da (`f6cfb53`). "Yük" = teste ayrılan CPU'larda meşgul döngüler ve `dd oflag=dsync` döngüleri. "fold equals in-order application on 20,000 random runs" testi yük altında 30 sn'nin 26,6–27,5 sn'sinde geçiyor (dokunulmadı).

## Tam suite

| dal | önce | sonra |
|---|---|---|
| hardening | 1310/1310 (`8995e16`) | 1316/1316 (`ec710d7`); CI analyze-test ✅ (`6d7af6f`) |
| indexed, bayrak kapalı | 1394/1394 (`5d3e7a1`) | 1400/1400 (`f6cfb53`); CI analyze-test ✅ (`e92b530`) |
| indexed, bayrak açık | 1394/1394 | 1400/1400; CI `test-sqlite` ✅ (`e92b530`) |

`flutter analyze` iki dalda da temiz.

## CI (son kod)

| run | dal / SHA | sonuç |
|---|---|---|
| 50260151689 Desktop builds | hardening `6d7af6f` | analyze-test, linux, windows (stale-lock adımı dahil), macos ✅ |
| 50260152971 Branch verification | hardening `6d7af6f` | android-release-jdk17, ios-unsigned ✅ |
| 50260919711 Desktop builds (runtime + 20x) | indexed `e92b530` | analyze-test, linux, windows, macos, runtime-windows, runtime-macos ✅; 20x tekrar üç OS'ta ✅; runtime-ios-simulator ilk denemede kapasite iptali, yeniden denemede ✅ (1K 13,7 s, 5K 21,3 s, izin cevapsız) |
| 50260921328 SQLite build verification | indexed `e92b530` | test-sqlite, android-sqlite, linux, windows, macos, web ✅; ios-unsigned-sqlite ilk denemede kapasite iptali, yeniden denemede ✅ |
| 50235800808 Desktop builds | indexed `863ef6f` | runtime-ios-simulator ✅ (D-6 kapısı); analyze-test'te `read_rules_test` ❌ → `f935e62` |

Altyapı kaynaklı iptaller ("not acquired by Runner", macOS arm64 kapasitesi) kod hatası sayılmadı ve bir kez yeniden denendi.

## Platform kabulü

| platform | nerede | kod | sonuç |
|---|---|---|---|
| Android | **Fiziksel** Xiaomi Redmi Note 12 Pro 5G, Android 14 | Journal `99812c5` → SQLite `9464bb4` (taşıma, yükseltme, D-1, D-3); D-4, D-5, D-6 için `863ef6f` (`d12b102` öncesi) | Aşağıda |
| Linux | **Yerel** CachyOS, iç içe KWin, izole HOME | `99812c5` / `9464bb4` release | Sürücü 15/15; 1K 2,0 s, 5K 14,0 s |
| Windows | **GitHub CI VM** (fiziksel değil) | `e92b530` release | 15/15; 1K 3,1 s, 5K 26,5 s (önceki koşuda 19,3 s; VM farkı) |
| macOS | **GitHub CI VM** (fiziksel değil) | `e92b530` release | 15/15; 1K 3,3 s, 5K 9,7 s; izin penceresine otomatik tıklama yok |
| iOS | **GitHub CI VM, Simulator** (debug) | `863ef6f` ve son kod `e92b530` | D-6 kapısı ✅ (iki kez); kabul/ret NOT TESTED |
| Web | **Yerel** Firefox, izole profil | `d12b102` | Geri yükleme, etiket düzeltmesi ✅ |

### Android (fiziksel cihaz, yalnızca `io.devopen.dondurma.acceptance`)

- **Yükseltme `7fbb61a` → `863ef6f`:**
  - 1000/1000 kayıt birebir aynı.
  - Bildirim reddi (`USER_FIXED`) korundu.
  - Soğuk açılış 1324 / 961 / 960 / 981 ms.
- **Yükseltme `863ef6f` → `9464bb4` (son kod):** 1000/1000 birebir aynı, soğuk açılış 965 ms.
- **Journal → SQLite 1K taşıma**, iki kez çalıştırıldı (`79b891c`→`863ef6f` ve `99812c5`→`9464bb4`):
  - Veri birebir aynı.
  - Çevrimdışı açılan 5 makalenin hepsi tam.
  - 5 yeniden başlatma; activity yeniden oluşturulurken tek PID.
  - Göçten sonra D-2 picker geri yüklemesi 647 ms / 276 ms.
  - Son dışa aktarımdaki "okundu" farkı (1 → 7) yalnızca açılan makalelerden.
- **D-1:** 20 WARM döngü, tek PID, en fazla 2 activity.
  - `863ef6f`: c1 229,1 → c20 227,8 MB (−1,3 MB), medyan +0,67 MB/döngü.
  - Son build `9464bb4`: c1 231,1 → c20 217,1 MB (−14,0 MB), medyan −1,62 MB/döngü.
- **D-4 (`863ef6f`):** `istanbul` ve `IĞDIR` kuralları "İSTANBUL trafiği yoğun" ve "Iğdır ılık hava" başlıklarını gizledi; diğer 7 başlık görünüyor. İki yeniden başlatmadan sonra aynı.
- **D-5 (`863ef6f`):** A–D dizileri önceki kabulle aynı. BACK önce klavyeyi, sonra aramayı kapatıyor, en son uygulamadan çıkıyor; tek PID.
- **D-6 etkisi (`863ef6f`, temiz kurulum):**

  | durum | sonuç |
  |---|---|
  | Cevapsız | Pencere açılıyor; BACK ile kapatılınca uygulama kullanılabilir (onboarding görünüyor). Soğuk açılış 1072 ms |
  | Kabul | `granted=true`; sonraki açılışta pencere yok (897 ms) |
  | Ret | Android 13+ sistem politikası gereği bir sonraki açılışta bir kez daha soruyor ("bir daha sorma" seçeneğiyle). İkinci retten sonra `USER_FIXED`, pencere yok (879 / 704 ms) |

  Uygulama her açılışta `requestPermission()` çağırıyor (önceden de böyleydi). Android pencereyi en fazla iki kez gösteriyor.
- **D-3 widget (`9464bb4`, sahibin izniyle başlatıcı ADB ile sürüldü):** **PASS.** Kanıtlar `~/dondurma-acceptance/stabilization/android/d3/`.
  - Sentetik yerel feed (`127.0.0.1:8766`, `adb reverse`). Kabul paketinde `pm clear`, ardından yedekten tek feed.
  - **Ekleme:** Widget listesinde "Dondurma (test)" altındaki kart ana ekrana sürüklendi. `dumpsys appwidget` sağlayıcıyı `LatestNewsWidgetReceiver` olarak gösteriyor. Widget "Son Eklenenler", sayaç 4, dört başlık ve göreli zamanları (1m–31m) gösterdi.
  - **Güncelleme:** Feed'e yeni madde eklenip uygulamada yenilenince widget 5'e çıktı, en üstte "haber 5 · now".
  - **Dokunma:** "haber 4" satırına dokunulunca uygulamada o makale açıldı (başlık ve özet doğru).
  - **Soğuk başlatma:** Uygulama `force-stop` edildikten sonra "haber 2" satırına dokunuldu. Uygulama soğuk başladı ve doğru makaleyi açtı; araya giren bildirim izni penceresi reddedildi. BACK ile uygulama listesine dönüldü.
  - **Yeniden açılış:** `force-stop` ve normal açılıştan sonra widget aynı içerikle çalışıyor; dokunma doğru makaleyi açıyor.
  - **Kaldırma ve yeniden ekleme:** "Remove" ile bağlı widget sayısı 0 oldu. Yeniden eklenen widget, uygulama açılmadan güncel 5 maddeyi hemen gösterdi; sonraki yenilemede 6'ya güncellendi.
  - **Log:** Uygulama sürecinde uygulamaya ait hata yok; yalnızca MIUI'nin `mi_exception_log` satırları var. ClassNotFound görülmedi.
  - **Bulgular (P3, main'de de var):**
    - İki widget'ın etiketi de "Dondurma (test)". Latest News ile Category listede ayırt edilemiyor.
    - Widget başlığı `widget_latest_news.xml` içinde "Son Eklenenler" olarak sabit; uygulama İngilizceyken de Türkçe.
  - **Category widget'ı denenmedi.**
  - **Ana ekran:** Test sonunda widget kaldırıldı. Başlatıcının kaydırdığı Google klasörü ve Cleaner eski yerlerine taşındı. Google arama çubuğu bir satır yukarıda kaldı.
- **Olay:** İlk D-6 denemesi MIUI'nin USB kurulum onayını ele alan yardımcıyı kullanmadı. Kurulum reddedildi, sonraki adımlar başlatıcıya etkisiz biçimde gitti (`settings-changes.log`). Tekrarı yardımcıyla yapıldı.
- **Son durum:** Kabul paketi SQLite `9464bb4` ile 1K veriyle kurulu. Downloads temiz, `adb reverse` yok, ekran-açık ayarları sahibin isteğiyle korunuyor.
- **Son APK'ler** (test anahtarı `626a71ff…`):
  - Journal `99812c5`: sha256 `a8e8999deea13f0b6cdfce97166c5dba0ac35b7e40d8c46f3764ab1ed370a445`
  - SQLite `9464bb4`: sha256 `2baa19e2e4032f35860375428b00c9d51e0284e7613ea27a5333347af70cf955`
  - `6d7af6f` yalnızca `Platform.isWindows` dalını değiştiriyor; Android ikilisinin davranışı aynı.

### iOS Simulator (run 50235800808 `863ef6f`; son kod run 50260919711 `e92b530`)

| senaryo | sonuç |
|---|---|
| Temiz kurulum, izin cevapsız | Uygulama açık, arayüz pencerenin arkasında çizili |
| 1K göç, izin cevapsız | 14,0 s / 13,7 s içinde etkin, 1000 kayıt, `integrity_check ok` |
| Kabul (S3) | **NOT TESTED**: Simulator erişilebilirlik ağacından "Allow" bulunamadı (`tapped=false`, AppleScript -1700) |
| Kapat-aç (S4) | Kayıtlar tam, yeni süreç |
| Arka plan / ön plan (S5) | Aynı süreç |
| Yeniden kurulum, 5K göç, cevapsız (S6) | 15,4 s / 21,3 s içinde etkin, 5000 kayıt, `integrity_check ok` |
| Ret (S7) | **NOT TESTED** (aynı neden); yeniden açılışta kayıtlar tam |
| Çevrimdışı okuma, yedekleme/geri yükleme | **NOT TESTED** (uygulama içi tıklama otomasyonu yok) |

İki koşuda da aynı sonuç: önce `863ef6f`, sonra son kod `e92b530` (ilk deneme kapasite iptali, yeniden denemede geçti).

## Veri bütünlüğü ve performans

| ölçüm | önceki kabul | bu tur |
|---|---|---|
| 1K / 5K anahtar özeti | `f28e175c…` / `b07596f7…` | Linux, Windows ve macOS'ta aynı |
| Android taşıma bütünlüğü | birebir aynı | birebir aynı (iki kez) |
| Android soğuk açılış | 1507 ms (5K yükseltme ilk açılış) | 933–1324 ms (1K) |
| Android D-1 | c1→c20 +6,8 MB | c1→c20 −1,3 MB (`863ef6f`), −14,0 MB (`9464bb4`) |
| Linux taşıma 1K / 5K | 1,0 s / 14,0 s | 2,0 s / 14,0 s |
| Windows taşıma 1K / 5K (VM) | 3,1 s / 19,3 s | 3,1 s / 26,5 s |
| macOS taşıma 1K / 5K (VM) | 0,1 s / 4,4 s (arayüz çizilmemişti, D-6) | 3,3 s / 9,7 s (arayüz açık) |
| iOS taşıma 1K / 5K (Simulator, debug) | — | 14,0 / 13,7 s ve 15,4 / 21,3 s (etkinleşme süresi, açılış dahil) |

CI VM süreleri koşudan koşuya değişiyor. Windows 5K altı koşuda 17,2–32,7 s arasında, sıçrama yok (düzeltmeden sonraki `f6cfb53` koşusu 17,2 s). macOS'taki artış, arayüzün artık çizilmesiyle açıklanıyor (temiz açılış RSS 108 → 189 MB).

## Kalan riskler

Bkz. [REMAINING-RISKS.md](REMAINING-RISKS.md), "Final stabilization sonrası" bölümü.
