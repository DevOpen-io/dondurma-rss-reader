# Phase 2 final raporu — güvenilirlik ve son doğrulama

[Teknik sağlamlaştırma dizini](README.md) · [Phase 1 raporu](FINAL-REPORT.md) · [Bulgular](FINDINGS.md)

## 1. Özet

Phase 1'den kalan önemli doğruluk, veri bütünlüğü ve yayın doğrulama sorunları ele alındı:

- **Regex:** Hiçbir geçerli kural artık sessizce düşmüyor. Geri izlemeye yatkın kurallar, öldürülebilir tek bir worker isolate'te zaman bütçesiyle çalışıyor. Polinom kuralda UI isolate'indeki takılma 2.336–2.399 ms'den 2,6–2,9 ms'ye indi.
- **Lifecycle:** Gate açılamazsa uygulama korumasız çalışmak yerine kapalı-güvenli moda geçiyor (fail-closed). Başlayamayan bir factory reset hiçbir şey silmiyor.
- **Restore:** Geri yükleme journal'lı ve hep-ya-hiç. Her adımda enjekte edilen hata ve gerçek bir `SIGKILL` sonrası durum, restore öncesiyle bayt bayt aynı.
- **Masaüstü:** Masaüstünde tek-örnek kilidi var: OS kilidi, gerçek süreçlerle doğrulandı.
- **Atlanan testler:** 10 testin hepsi artık gerçekten koşuyor. Biri gerçek bir ürün hatası çıkardı (masaüstü kısayolları açılışta çalışmıyordu).
- **Android:** JDK 17 tanısı yerelde yeniden üretildi. Düzeltme hem yerelde Temurin 17 ile hem de GitHub Actions'ta doğrulandı.
- **Platformlar:** Android (release + lint), iOS (imzasız), Linux, Windows ve macOS CI'da derleniyor.

Karar: **HARDENING COMPLETE WITH LIMITATIONS** (bkz. §30). Yayına hazırlık: **NOT READY**.

## 2–4. Commit'ler ve branch

| | Commit |
|---|---|
| Orijinal `main` baseline | [`36636e6`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/36636e6d5710d38860a12e3541bf715aebc125e5) |
| Phase 1 adayı | [`936862c`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/936862c) |
| Phase 2 adayı (son kod commit'i) | [`230ef7d`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/230ef7d); sonraki commit'ler yalnız dokümantasyondur |
| Branch | https://github.com/DevOpen-io/dondurma-rss-reader/tree/feat/technical-hardening |

Merge, tag, sürüm artışı, release ya da store gönderimi yapılmadı. Force push yok.

## 5. Phase 2 commit listesi

| Commit | Konu |
|---|---|
| [`01d7b69`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/01d7b69) | Android splash öznitelikleri `tools:targetApi` (lintDebug NewApi ×4) |
| [`976033f`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/976033f) | Regex: öldürülebilir bütçeli worker, kural düşürülmüyor, UI durumu (EN/TR/ES) |
| [`52583a8`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/52583a8) | Lifecycle fail-closed gate; başlayamayan reset hiçbir şey silmez |
| [`3a9e83b`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/3a9e83b) | Backoff: öğrenilmiş yönlendirme hedefinin host'u da soğutulur ve kontrol edilir |
| [`c4f96e8`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/c4f96e8), [`13c25e3`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/13c25e3) | TH-035 kararı ve host anahtarı testleri |
| [`b1814f6`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/b1814f6) | Restore journal: hep-ya-hiç geri yükleme ve açılışta kurtarma |
| [`d4683c1`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/d4683c1), [`2c8acb5`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/2c8acb5), [`ec8492c`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/ec8492c) | Masaüstü tek-örnek: OS depolama kilidi ve native pencere devri |
| [`bf9fffd`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/bf9fffd), [`c9a2b90`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/c9a2b90) | Gerçekçi gövdelerle storage ölçeklemesi, [ADR-001](ADR-001-storage-body-separation.md) |
| [`84c6797`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/84c6797), [`f2db49a`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/f2db49a) | `branch-verify.yml`: JDK 17 Android release + lint, imzasız iOS (secret kullanmıyor) |
| [`6451096`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/6451096) | CI'da yakalanan, bu fazın getirdiği flaky test düzeltildi |
| [`211f5ad`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/211f5ad), [`183c8f4`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/183c8f4), [`8282557`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/8282557) | Atlanan 10 masaüstü testi: harness, kısayol odak hatası, eskimiş assertion |
| [`56b0be0`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/56b0be0) | Regex responsiveness benchmark'ı ve Phase 2 ham ölçümleri |
| [`7a454c7`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/7a454c7) | Gerçek süreç worker'ları önceden derlenmiş bundle'dan (native-asset yarışı) |
| [`9fe4417`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/9fe4417) | Bu rapor ve önceki belgelerin uzlaştırılması |
| [`a76e3de`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/a76e3de) | İncelemede bulundu: tek seferlik anahtar kelime kararları worker kararını bekliyor (cache üyeliği, rozetler) |
| [`9a61ff7`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/9a61ff7) | İncelemede bulundu: bekleyen reset kurtarılamazsa `pending`; reddedilen refresh hata fırlatmıyor |
| [`230ef7d`](https://github.com/DevOpen-io/dondurma-rss-reader/commit/230ef7d) | İncelemede bulundu: arka plan görevi restore journal'ını asla geri almaz, geçişi atlar |

## 6–7. Düzeltilen problemler ve kök nedenler

| ID | Problem | Kök neden | Çözüm | Regresyon testi |
|---|---|---|---|---|
| TH-006/021 | Geçerli regex kuralları (`/(foo\|bar)+/`, `/(colou?r)+/`) Phase 1'de sessizce uygulanmaz oldu; polinom kurallar (`a*a*x`) UI'yi dondurabiliyordu | Sözdizimsel ret, eşleştirme UI isolate'inde senkron | Statik sınıflama: güvenli kurallar doğrudan, diğer tüm geçerli kurallar tek bir uzun ömürlü worker isolate'te. Eşleştirme başına 250 ms bütçe aşılırsa `Isolate.kill` ile worker sonlandırılıyor (JIT ve AOT'ta 0–4 ms'de durduğu ölçüldü), kural o oturum için "çok yavaş" olarak duraklatılıyor ve UI'de gösteriliyor | `bounded_regex_matcher_test` (9), `keyword_rules_test`, `keyword_input_sheet_test`, `read_rules_test` |
| TH-022 | Gate açılamayınca uygulama korumasız çalışıyordu | `installAppLifecycleGate` hatayı yutuyordu | `UnavailableLifecycleGate`: tüm yayın ve reset işlemleri `LifecycleUnavailable` ile kapalı-güvenli. Gerçek gate'i en çok 30 sn'de bir yeniden açmayı deniyor. UI bir kez nedenini söylüyor | `lifecycle_failure_paths_test` (bozuk journal, izinsiz dizin, yeniden açılma) |
| TH-023 | Başlayamayan reset yine de yer imlerini ve ayarları siliyordu | UI, sonuçtan bağımsız olarak bellek ve kutu temizliği yapıyordu | `AppResetService.start` → `completed` / `pending` / `notStarted`. Bellekteki durum ancak journal kalıcı olduktan sonra bırakılıyor | aynı dosya (4 test) |
| TH-005 (kalan) | Restore tek transaction değildi | 3 kutuya 6 adımda yazım | `RestoreJournal`: önceki durum ilk yazımdan önce kalıcı kaydediliyor. Hata halinde geri alma ve sağlayıcıları yeniden yükleme; süreç ölümünde açılışta geri alma (UI ve arka plan). Yer imi kayıtları ancak commit sonrası | `restore_transaction_test` (20; gerçek `SIGKILL` dahil) |
| TH-024 | İkinci masaüstü örneği aynı depoyu açabiliyordu | Linux `G_APPLICATION_NON_UNIQUE`, Windows'ta mutex yok | `instance.lock` üzerinde OS kilidi (flock/LockFileEx; süreç ölünce kendiliğinden serbest), native devir (Linux GApplication, Windows mutex + pencereyi öne getirme, macOS `NSRunningApplication`) | `storage_instance_lock_test` (7, gerçek süreçler) |
| TH-012 | 10 atlanan masaüstü testi | 8'i: sahte zaman diliminde başlayan Hive yazımı kutu kilidini tutuyordu. 1'i: **ürün hatası**, kısayollar odak kabuğun içinde değilken çalışmıyordu. 1'i: eskimiş test (explorer bilerek 0 genişlikte bağlı kalıyor) | Harness `runAsync`, `Focus(autofocus)`, assertion "hit-testable değil" olarak değiştirildi | testlerin kendisi |
| TH-036 (bir kısmı) | Masaüstü kısayolları açılışta çalışmıyordu | yukarıdaki odak hatası | `183c8f4` | "Focus Read Mode toggles and Escape exits it" |
| Yeni | Öğrenilmiş yönlendirmeyle çekilen feed'in 429'u hedef host'u soğutmuyordu; soğumuş hedef feed'i durdurmuyordu | backoff yalnız abonelik URL'sinin host'unda tutuluyordu | `isBackedOff` / `recordFailure` `fetchUrl` alıyor (ekleyici, koruma zayıflamıyor) | `feed_redirect_backoff_test`, `feed_backoff_test` |
| Yeni | `lintDebug` 4 NewApi hatası | splash öznitelikleri API 27/29, minSdk 24 | `tools:targetApi`; lint açık | JDK 17 `lintDebug` geçti |
| Yeni (bu faz) | CI'da flaky test | yeni testte dispose sonrası okundu yazımı tearDown ile yarışıyordu | flush, dispose, idle | 20/20 |
| TH-006 (inceleme) | Bütçeli kurallar tek seferlik kararlarda hiç uygulanmıyordu: temp cache üyeliği (arka plan isolate'i dahil) dışlanan makaleleri cache'liyordu; okunmamış rozetleri bekleyen kararı "gizli değil" olarak önbellekte tutuyordu | Bekleyen karar "eşleşmiyor" sayılıyordu, yalnız liste yeniden hesaplanıyordu | `KeywordExcluder.settle` (üyelik, karar vermeden önce bekliyor); rozet önbelleği kararlar değişince sıfırlanıyor | `s4_temp_cache_selection_test`, `read_rules_test` (ikisi de düzeltmesiz kırmızı) |
| TH-023 (inceleme) | Kurtarılamayan bekleyen bir reset üzerinde `start` "hiçbir şey silinmedi" diyordu | Kurtarma hatası `notStarted`'a düşüyordu | `pending` | `lifecycle_failure_paths_test` |
| TH-022 (inceleme) | Kalıcı olarak kapalı gate'te timer/bağlantı/resume refresh'leri her seferinde işlenmemiş hata üretiyordu | `refreshAll` `LifecycleResetPending`'i fire-and-forget çağırana fırlatıyordu | Reddedilen geçiş boş sayılıyor, ilerleme "başarısız" | `refresh_reset_pending_test` |
| Restore (inceleme) | Arka plan görevi, UI'de süren bir restore'u geri alabilirdi (yavaş devir) | Arka planda `RestoreJournal.recover()` | Journal varken arka plan geçişi atlanıyor, geri almayı yalnız uygulama girişi yapıyor | belgelendi (arka plan isolate testi yok) |
| Yeni (harness) | Gerçek süreç testleri 20× koşuda 7/20 düşüyordu | eşzamanlı `dart run` worker'larında native-asset geçici dizini yarışı | worker başına önceden derlenmiş `dart build cli` bundle'ı | aynı 20× koşu 20/20 |

## 8. Kalan riskler

Güncel liste: [REMAINING-RISKS.md](REMAINING-RISKS.md). Öne çıkanlar:

- **Regex:** Bekleyen karar sırasında kural "eşleşmiyor" sayılıyor; bütçeli bir kural ilk geçişte öğeyi gösterip karar gelince gizliyor (kısa bir titreşim). Duraklatılan kural yalnız o oturum için duraklatılıyor ve her açılışta bir kez yeniden deneniyor.
- **Tek-örnek:** Native devir Windows/macOS'ta yalnız CI'da derlendi, hiç çalıştırılmadı. Windows `FindWindowW` sabit pencere başlığına dayanıyor, yerelleştirilmiş başlıkla pencere öne gelmeyebilir.
- **Kilit alınamazsa:** Uygulama yalnız bir log satırıyla exit 1 yapıyor. Masaüstü simgesinden açılışta bu satır görünmüyor.
- **Masaüstü odak:** Ctrl+F → Esc sonrası odak yeniden kabuğun dışına düşebilir (test edilmedi).
- **Bütçeli regex kararları partinin sonunda yayınlanıyor:** Binlerce öğede bütçenin altında kalan yavaş bir kural, parti bitene kadar ne etkisini ne durumunu gösterir.
- **Storage:** Gerçekçi gövdelerle 1.000 kayıtta mutasyon başına 248 ms, bunun ~200 ms'si UI isolate'ini blokluyor ([ADR-001](ADR-001-storage-body-separation.md)). Body separation öneriliyor; göç bu fazda yapılmadı.
- **Restore:** Hive'ın kendi fsync garantisi kadar dayanıklı; disk dolu durumu gerçek ortamda sınanmadı.
- **Yayın:** Store secret'ları hâlâ eksik.

## 9. Regex uyumluluğu

| Desen sınıfı | Phase 1 | Phase 2 |
|---|---|---|
| Düz kelime, `title:`, tek değişken niceleyicili regex | doğrudan | doğrudan (aynı) |
| `(foo\|bar)+`, `(colou?r)+`, `(\w+\s?)+`, `(a\|aa)+`, `(a+){12}` | **reddediliyordu** (sessizce uygulanmıyordu) | geçerli, bütçeli worker'da |
| `a*a*x`, `\d+-\d+`, `\w*\w*\w*x` (polinom) | UI isolate'inde senkron (1,4 s / 34 s) | bütçeli worker'da; yavaş metinde duraklatılıyor |
| Derlenmeyen / boşla eşleşen | uygulanmıyor, UI söylemiyordu | uygulanmıyor, sheet'te hata ikonu ve açıklama, dokununca düzenleme |
| Kaydedilmiş kurallar | — | hiçbiri silinmiyor ya da yeniden yazılmıyor |

Sınıflayıcı muhafazakâr: örneğin `\(a+\)+x` güvenli olduğu halde bütçeli yola gidiyor. Bunun sonucu yalnız bir worker turu; sonuç değişmiyor.

## 10. Regex performansı ve UI tepkiselliği

Host VM (JIT), aynı benchmark dosyası, baseline ve Phase 2 iki kez (ham: [benchmarks/phase2/](benchmarks/phase2/)):

| Senaryo | Metrik | Orijinal baseline | Phase 2 | Fark | Yöntem |
|---|---|---:|---:|---:|---|
| Polinom kural, 40 × 300 karakter | En uzun UI takılması | 2.336 / 2.399 ms | 2,9 / 2,6 ms | −%99,9 | 2 ms timer gap, A/B ×2 |
| Alternation, 2.000 öğe | İlk geçiş (senkron) | 15,8 / 16,6 ms | 27,4 / 24,9 ms | +~%60 (+~10 ms) | aynı |
| Alternation, 2.000 öğe | İlk geçişte görünen | 1.000 (hemen filtreli) | 2.000 → karar sonrası 1.000 | davranış farkı | aynı |
| Düz kelime, 20.000 öğe | Tek soğuk geçiş | 65,8 ms (5 tur medyan) | 85,6 ms | +%30 | dönüşümlü A/B ×5, JIT soğuk |
| Düz kelime, 10.000 öğe | Isınmış filtre (3+20) | 28,76 ms | 28,80 ms | +%0,1 | dönüşümlü A/B ×3 |
| Arama, 10.000 öğe | Isınmış | 32,26 ms | 31,75 ms | −%1,6 | aynı |

**Değerlendirme:** Polinom ve üstel kurallardaki takılma ortadan kalktı.

- **Doğrudan yol:** Isındıktan sonra fark yok. Tek bir soğuk JIT geçişinde %30 yavaşlık tekrarlandı (5 turun 4'ünde). Bu **JIT soğuk modda doğrulanmış** bir farktır; release AOT'ta ölçülmedi.
- **Bütçeli kural:** İlk geçişte ~10 ms ek maliyeti ve "önce görünür, sonra gizlenir" davranış farkı var. Bu kabul edilmiş bir ödünleşimdir.

## 11. Lifecycle kurtarma sonuçları

Gerçek geçici dosya sistemi üzerinde ([`lifecycle_failure_paths_test`](../../test/lifecycle_failure_paths_test.dart)):

- **Bozuk journal ve izni olmayan lifecycle dizini:** gate `UnavailableLifecycleGate` oluyor ve her işlem `LifecycleUnavailable` atıyor. `publishInEra` false dönüyor, eylem çalışmıyor. `AppResetService.start` → `notStarted`, `onStarted` çağrılmıyor, hiçbir veri silinmiyor. Journal baytları değişmiyor.
- **Yeniden açılma:** Sahte saatle 30 sn pencerelerinde yeniden deneniyor, ikinci denemede gerçek gate'e devrediyor. İlk taslaktaki bir önbellek hatası bu testle yakalandı.
- **Başladıktan sonra hata:** Bir aşama başarısız olunca reset `pending` kalıyor. Bir sonraki açılış (`installAppLifecycleGate`) onu tamamlıyor; yalnız journal'daki aşamalar çalışıyor.
- **Süreç öldürme:** Mevcut gerçek süreç öldürme testleri (`lifecycle_coordinator_test` 485/535/576) yeşil.

## 12. Transactional restore sonuçları

[`restore_transaction_test`](../../test/restore_transaction_test.dart), 20 test:

- **Süreç içi hata:** 7 sınırın (`folders`, `subscriptions`, `bookmarks`, `tags`, `readState`, `settings`, `commit`) her birinde enjekte edilen hata sonrası 3 kutu ve 5 `feeds` anahtarı restore öncesiyle aynı. Sağlayıcılar (abonelik, ayar, yer imi, okundu) da eski hallerinde; kalıcı kayıt oluşmuyor.
- **Simüle süreç ölümü:** 7 sınırda kutular diskten yeniden açılınca `RestoreJournal.recover()` durumu geri alıyor. İkinci çağrı no-op (idempotent).
- **Gerçek `SIGKILL`:** Ayrı bir `flutter_tester` süreci, yer imleri yazıldıktan sonra kendini öldürüyor. Açılışta durum geri alınıyor.
- **Başarılı restore:** Mevcut veri korunuyor, aynı GUID'li iki feed'in yer imi geliyor, geri yüklenen `autoFullText` uygulanıyor.
- **Diğer senaryolar:**
  - Aynı yedek ikinci kez alınınca değişiklik yok.
  - Etiketsiz, kayıtlı aramasız eski `version 1` yedek sorunsuz geliyor.
  - Geçersiz belge journal yazmıyor.
  - Çözülmemiş journal varken yeni restore başlamıyor.
  - Okunamayan journal, veriye dokunmadan bırakılıyor.

Bildirim davranışı: geri yüklenen aboneliklere eskisi gibi yeni bildirim epoch'u veriliyor (ilk çekim sessiz). Restore sırasında arka plan yenilemesi engellenmiyor. Geri alınan bir restore'un yeni feed'leri için cache'e düşen öğeler, abonelik olmadığından sonraki refresh'te düşüyor (belgelenmiş sınır).

## 13. Masaüstü tek-örnek sonuçları

- **Gerçek süreç testleri (Linux, 7/7):** eşzamanlı ikinci süreç <5 sn'de "meşgul" alıp exit 0 yapıyor. Art arda 3 açılış sorunsuz. Sahip `SIGKILL` ile öldürülünce yeniden açılış kilidi alıyor. 6 süreç aynı anda başlatılınca tam 1'i kazanıyor. Yazılamayan dizin açık hata veriyor (exit 1, dosya oluşmuyor). İki ayrı depo kökü ikisinde de başarılı.
- **Gerçek uygulama (Linux release, gamescope headless + özel D-Bus + yalıtılmış `HOME`/`XDG_*`):** ikinci örnek 0,42 sn'de exit 0 yaptı, ilki çalışmaya devam etti. İlki `SIGKILL` ile öldürüldü, yeniden açılış başarılı.
- **Sınırlar:** Pencerenin öne gelmesi gözlenmedi. Windows/macOS native devir yalnız CI'da derlendi ([run 48555078601](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555078601)).

## 14. Gerçek çalışma zamanı doğrulaması

| Platform | Ortam | Yapılan | Sonuç |
|---|---|---|---|
| Android | Yeni yalıtılmış AVD (`dondurma-hardening`, Android 17, x86_64, swiftshader, `-no-window`); mevcut AVD'lere dokunulmadı | Release APK (test anahtarı) kurulumu; onboarding ekran görüntüsü ve UI ağacı; "Skip for now"; yerel HTTP feed sunucusu (`adb reverse`) ile feed ekleme | Kuruldu ve açıldı. Önce yanlış URL ile uygulama doğru hata mesajını verdi (otomasyon hatası), sonra feed yerel sunucudan HTTP 200 ile çekildi. Bundan sonraki adımlarda `uiautomator dump` animasyonlu Flutter ekranında takıldı ve emülatör bir kez düştü; makale açma, yer imi, yedek, reset adımları **otomasyonla tamamlanamadı** |
| Android | aynı | Soğuk/sıcak açılış, PSS (§20) | ölçüldü |
| Linux | Release bundle, gamescope headless, özel D-Bus, yalıtılmış veri | Açılış, ikinci örnek, `SIGKILL` + yeniden açılış, RSS | Çalıştı. RSS açılıştan ~4 sn sonra 232.820 KB, 10 sn sonra 13.552 KB okundu; düşüş açıklanamadı, bu yüzden bellek metriği olarak kullanılmıyor. Ekran görüntüsü alınamadı: ImageMagick nested Xwayland kökünü yakalayamadı. Etkileşim aracı (xdotool) yok |
| Windows, macOS, iOS | — | Çalıştırılmadı | **NOT VERIFIED** (yalnız CI derlemesi) |

Ekran görüntüleri ve ham çıktılar oturum scratch dizininde kaldı; depoya alınmadı.

## 15. Android JDK 17 doğrulaması

| Adım | Sonuç |
|---|---|
| Kök neden, CI günlüğü | `Message: 'java.lang.Object java.util.List.removeLast()'` |
| Kök neden, AGP notları | 9.3.2 Lint: "[Issue #522845800] AGP 9.3 lint crashes on JDK 17 — NoSuchMethodError: java.util.List.removeLast() in bundled intellij-core JavaDocParser" |
| Yerel JDK | Eclipse Temurin **17.0.21.1+2** (Adoptium API, SHA-256 doğrulandı), `~/developer/jdk/` altında yalıtılmış, sistem Java'sına dokunulmadı |
| Baseline `36636e6` (AGP 9.3.1) + JDK 17, `:app:lintVitalAnalyzeRelease` | **BUILD FAILED**: aynı `NoSuchMethodError`. **Hata yerelde yeniden üretildi** |
| Phase 2 (AGP 9.3.2) + JDK 17 | `lintVitalAnalyzeRelease` ✓, `assembleRelease` ✓ (78,4 MB), `bundleRelease` ✓ (76,1 MB), `assembleDebug` ✓, `lintDebug` ✓ (`01d7b69` sonrası), `lintVitalRelease` ✓ |
| GitHub Actions (Temurin 17, `branch-verify`) | `android-release-jdk17` ✓ ([48550835176](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48550835176), [48555079523](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555079523)) |

İmza: yerelde atılabilir bir test anahtarı, CI'da runner içinde üretilen bir throwaway anahtar kullanıldı. İkisi de üretim imzası değil. Üretim imzalı APK ve store yayını **BLOCKED** (secret'lar).

## 16. GitHub Actions bağlantıları

| Run | Commit | Sonuç |
|---|---|---|
| [48546862112](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48546862112) Desktop builds | `936862c` | analyze-test ✓, linux ✓, windows ✓, macos ✓ |
| [48550714153](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48550714153) Desktop builds | `c9a2b90` | **analyze-test ✗** (bu fazın getirdiği flaky test), linux ✓, windows ✓, macos ✓ |
| [48550835176](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48550835176) Branch verification | `f2db49a` | android-release-jdk17 ✓, ios-unsigned ✓ |
| [48555078601](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555078601) Desktop builds | `6451096` | tümü ✓ |
| [48555079523](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555079523) Branch verification | `6451096` | tümü ✓ |
| [48561012706](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48561012706) Desktop builds | `9fe4417` | analyze-test ✓, linux ✓, windows ✓, **macos: runner atanmadı** (0 adım) |
| [48561015133](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48561015133) Branch verification | `9fe4417` | android-release-jdk17 ✓, ios-unsigned ✓ |
| [48564024116](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48564024116) Desktop builds (yeniden) | `9fe4417` | analyze-test ✓, linux ✓, windows ✓, **macos: runner yine atanmadı** |
| [48567848270](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48567848270) Desktop builds | `5327973` (kod = `230ef7d`) | analyze-test ✓, linux ✓, windows ✓, **macos: runner atanmadı** |
| [48567850890](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48567850890) Branch verification | `5327973` | android-release-jdk17 ✓, **ios-unsigned: runner atanmadı** |

macOS runner'ı gerektiren işler (macOS masaüstü, iOS) son üç denemede GitHub kapasitesi nedeniyle hiç başlamadı (0 adım). En son yeşil oldukları koşu `6451096`: [48555078601](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555078601), [48555079523](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555079523). O commit'ten sonra native koda dokunulmadı, yalnız Dart/test/doküman değişti. Son aday için macOS ve iOS derlemesi bu yüzden **NOT VERIFIED** sayılmalı ve yeniden tetiklenmeli.

Store/tag workflow'ları (`build-and-release`, `github-apk-release`) branch push'unda tetiklenmez. Tetikleyiciler incelendi, değiştirilmedi.

## 17. Platform doğrulama matrisi

| Platform | Analyze | Tests | Debug build | Release build | Runtime | Verdict |
|---|---|---|---|---|---|---|
| Android | ✓ | ✓ (host) | ✓ JDK 17 | ✓ JDK 17 APK/AAB, yerel + CI (test/throwaway anahtar) | Kısmi: emülatörde açılış, onboarding, feed çekme, açılış/bellek ölçümü | Derleme doğrulandı; runtime kısmi; üretim imzası BLOCKED |
| iOS | ✓ | — | — | ✓ CI imzasız `--no-codesign` | NOT VERIFIED | Yalnız derleme |
| macOS | ✓ | — | — | ✓ CI | NOT VERIFIED | Yalnız derleme |
| Windows | ✓ | — | — | ✓ CI | NOT VERIFIED | Yalnız derleme |
| Linux | ✓ | ✓ (masaüstü testleri dahil, 0 atlanan) | — | ✓ yerel + CI | Kısmi: headless gerçek süreç, tek-örnek davranışı | Derleme + süreç düzeyi |
| Web | ✓ (ortak) | — | — | NOT BUILT | NOT VERIFIED | Kapsam dışı |

macOS en son [48555078601](https://github.com/DevOpen-io/dondurma-rss-reader/actions/runs/48555078601) (`6451096`, native tek-örnek kodu dahil) koşusunda yeşildi. Sonraki iki denemede GitHub macOS runner'ı atanmadı; sonraki commit'ler macOS native koduna dokunmuyor (Dart ve test değişiklikleri).

## 18. Storage ölçeklenebilirliği

[ADR-001](ADR-001-storage-body-separation.md): gerçekçi gövdelerle (log-normal 4–64 KiB, medyan ~16 KiB).

| Kayıt | Dosya (mevcut / prototip indeks) | Tek güncelleme (ms) | Sıcak okuma (ms) | maxRss (MiB) |
|---:|---|---:|---:|---:|
| 100 | 1,95 MB / 0,064 MB | 41 / 8,5 | 13 / 1,0 | 221 / 166 |
| 1.000 | 21 MB / 0,65 MB | 248 / 13 | 131 / 2,8 | 662 / 216 |
| 5.000 | 105 MB / 3,3 MB | 1.031 / 66 | 349 / 7,7 | 2.144 / 390 |
| 10.000 | 214 MB / 6,5 MB | 2.367 / 57 | 830 / 7,5 | 3.738 / 681 |
| 25.000 | 537 MB / 16,5 MB | 6.229 / 139 | 3.290 / 14 | 8.841 / 1.383 |
| 50.000 | atlandı / 33 MB | — / 281 | — / 26 | — / 1.060 |
| 100.000 | atlandı / 66 MB | — / 608 | — / 86 | — / 1.839 |

Mevcut tasarım 1.000 kayıtta mutasyon başına ~200 ms boyunca UI isolate'ini blokluyor. Body separation prototipi bunu 5 ms'nin altına indiriyor ve yazma büyütmesini ~30 kat azaltıyor. Karar: body separation öneriliyor. Bu fazda üretim göçü yapılmadı (onay gerektirir). Phase 1'in sweep optimizasyonu korundu.

## 19. Benchmark ham veri yolları

- [benchmarks/baseline.json](benchmarks/baseline.json), [benchmarks/final.json](benchmarks/final.json), [benchmarks/comparison.csv](benchmarks/comparison.csv), [benchmarks/ab-1000/](benchmarks/ab-1000/) — Phase 1.
- [benchmarks/storage-scaling/](benchmarks/storage-scaling/) — ADR-001, tekrar koşuları dahil.
- [benchmarks/phase2/](benchmarks/phase2/):
  - `regex_{base,head}_{1,2}.json`
  - `plain_cold/`
  - `filter_warm/`
  - `android_startup_ab.csv`
  - `android_startup_ab_DISCARDED_loaded.csv` (eşzamanlı CPU yükü altında alındığı için atılan koşu)

## 20–21. Önce/sonra performans, RAM ve CPU

| Metrik | Orijinal baseline | Phase 1 adayı | Phase 2 adayı | Mutlak fark | Yüzde fark | Yöntem |
|---|---:|---:|---:|---:|---:|---|
| Android soğuk açılış (medyan, n=17) | 1.026 ms | ölçülmedi | 1.078 ms | +52 ms | +%5,1 (**belirsiz**: %95 GA −1.048…+200 ms) | Yalıtılmış AVD, release, `am start -W`, dönüşümlü A/B ×3 tur, her blok öncesi `pm clear` |
| Android sıcak açılış (medyan, n=18) | 51 ms | ölçülmedi | 51,5 ms | +0,5 ms | +%1 (**belirsiz**: −124,5…+26 ms) | aynı |
| Android PSS, boşta (3 tur) | 137.985 / 138.303 / 138.529 KB | ölçülmedi | 136.505 / 139.240 / 138.691 KB | ≈0 | ≈%0 | `dumpsys meminfo` |
| Linux release RSS | ölçülmedi | ölçülmedi | 232.820 KB (açılıştan ~4 sn sonra) → 13.552 KB (+10 sn), açıklanamadı | — | — | `/proc/<pid>/status`; güvenilir metrik sayılmadı |
| Regex polinom UI takılması | 2.336–2.399 ms | (aynı kod yolu, ölçülmedi) | 2,6–2,9 ms | −2,3 s | −%99,9 | §10 |
| Cleanup sweep, 1.000 kayıt | 3.481 ms | 38,4 ms | (değişmedi) | −3.443 ms | −%98,9 | Phase 1 |
| Isınmış filtre, 10.000 öğe | 28,76 ms | ~28,3 ms | 28,80 ms | +0,04 ms | +%0,1 | §10 |

**Ölçülmeyenler:**

- UI kare P95/P99 ve janky frame (Flutter Impeller/SurfaceView için `gfxinfo` anlamlı değil; DevTools oturumu yapılmadı).
- Uygulama düzeyinde CPU yüzdesi, çevrimdışı makale açılış gecikmesi, arama gecikmesi (cihazda).
- Batarya.

Bunlar için değer uydurulmadı.

## 21. Test sayısı

| | Orijinal baseline | Phase 1 adayı | Phase 2 adayı | Fark (P1→P2) |
|---|---:|---:|---:|---:|
| Toplam | 1.104 | 1.127 | 1.185 | +58 |
| Geçen | 1.104 | 1.117 | 1.185 | +68 |
| Başarısız | 0 | 0 | 0 | 0 |
| Atlanan | 0 (22'si boşa geçiyordu) | 10 | **0** | −10 |
| Test dosyası | 103 | 107 | 112 | +5 |

## 22–23. Başarısız ve atlanan testler

Başarısız: yok. Atlanan: yok. Phase 1'deki 10 atlanan testin her biri artık linux varyantıyla koşuyor ve geçiyor (§6–7, TH-012).

## 24. Flaky test sonuçları

- **Kritik dosyalar, ilk 20× koşu: 7/20 koşuda birer hata.** Phase 2 ve eşzamanlılık/lifecycle/kalıcılık dosyaları (20 dosya) 20 kez koşuldu. 6 hata önceden var olan `lifecycle_coordinator_test` gerçek süreç testlerinde, 1 hata yeni `storage_instance_lock_test`'teydi. Kök neden: `dart run` ile başlatılan worker'lar eşzamanlıyken süreç başına native-asset geçici dizininden `liblifecycle_mutex.so`'yu bazen bulamıyordu ("cannot open shared object file"). Bu bir harness yarışıydı, kilitleme hatası değildi. İkinci bir dosyanın da eşzamanlı worker başlatmasıyla görünür oldu. Düzeltme: worker'lar dosya başına bir kez `dart build cli` ile derlenip doğrudan çalıştırılıyor.
- **Kritik dosyalar, düzeltme sonrası aynı 20× koşu: 20/20**, koşu başına 287 test, 0 hata.
- **İncelemede bulunan düzeltmelerin dokunduğu 6 dosya: 20/20** (61 test/koşu).
- **Yeni Phase 2 dosyaları:** 20/20 (38 test/koşu).
- **Flaky düzeltmesi:** Bu fazda CI'da bir flaky test yakalandı (`read_rules_test` tearDown yarışı, run 48550714153) ve kök nedeninden düzeltildi (`6451096`). Rastgele bekleme kullanılmadı.

## 25. Kapsam

| Orijinal baseline | Phase 1 adayı | Phase 2 adayı | Fark (baseline→P2) |
|---:|---:|---:|---:|
| %75,42 (10.982/14.561) | %76,85 (11.235/14.619) | **%77,55** (11.630/14.996) | +2,13 puan |

## 26–27. Analyzer ve format

- **Analyzer:** `flutter analyze` 0 issue.
- **Format:** `dart format --set-exit-if-changed lib test tool`, 36 dosya. Liste baseline'daki 36 dosyayla birebir aynı (`diff` boş), yani yeni format ihlali yok. Önceden var olan 36 ihlal, işlevsel değişikliklerle karışmasın diye bu fazda düzeltilmedi; ayrı ve yalnız-format bir commit olarak öneriliyor.

## 28. Güvenlik değerlendirmesi

- **Kapatılan:** Regex DoS'un tamamı (tek seferlik karar yolları dahil, `a76e3de`) (üstel + polinom) artık UI isolate'ini bloklayamıyor. Worker öldürülebiliyor, sonsuz eşleştirme yok.
- **Yeni yüzey:** Yeni CI workflow'u secret kullanmıyor, artifact yüklemiyor, yalnız bu branch'e push'ta çalışıyor. `instance.lock` kullanıcının uygulama destek dizininde.
- **Bilinen yeni kritik güvenlik sorunu yok.**
- **Açık kalan (LOW):** TH-033 (URL loglama), TH-034 (harici açma şeması), TH-038.

## 29. Manuel doğrulama gerekenler

1. Masaüstünde (Linux/Windows/macOS) ikinci açılışın mevcut pencereyi öne getirmesi; Windows'ta TR/ES başlıkla.
2. Kilit alınamadığında exit 1'in kullanıcıya görünür olmaması: masaüstü simgesinden açılışta davranış.
3. Ctrl+F → Esc sonrası kısayolların çalışması; Tab'ın 0 genişlikli panellere girmemesi.
4. Android cihazda uçtan uca akış: feed, makale, tam metin, yer imi, yedek/restore, factory reset, yeniden başlatma.
5. Bütçeli bir regex kuralının ilk geçişteki "önce görünür, sonra gizlenir" davranışının kabul edilebilirliği (ürün kararı).
6. Üretim imzalı yayın ve store gönderimi (secret'lar).

## 30. Karar

**Hardening: `HARDENING COMPLETE WITH LIMITATIONS`.**

Son kalite kapıları (`230ef7d`): `flutter analyze` 0 issue; 1.185 test geçti, 0 başarısız, 0 atlanan; kapsam %77,55; format listesi baseline ile aynı (36, yeni ihlal yok).

Gerekçe:

- Phase 2'nin zorunlu kıldığı doğruluk ve veri bütünlüğü sorunları kök nedenlerinden çözüldü ve testlendi: regex güvenliği ve uyumluluğu, lifecycle fail-closed, başlayamayan reset, transactional restore, masaüstü depo sahipliği, atlanan testler.
- Bilinen yeni bir veri kaybı regresyonu yok.
- Bu çalışmanın kendi getirdiği hatalar inceleme ya da CI'da yakalanıp düzeltildi.

Sınırlamalar:

- Windows/macOS/iOS'ta çalışma zamanı doğrulaması yok.
- Android uçtan uca akış otomasyonla tamamlanamadı.
- UI kare metrikleri ölçülmedi.
- Storage'ın ölçeklenme sorunu ADR ile belgelendi ama göç onay bekliyor.

**Release readiness: `NOT READY`.** Üretim imzası ve store secret'ları eksik; Windows, macOS ve iOS için çalışma zamanı doğrulaması yok.
