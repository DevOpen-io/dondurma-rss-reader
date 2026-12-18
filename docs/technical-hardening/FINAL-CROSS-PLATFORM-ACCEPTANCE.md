# Son çapraz platform kabulü

> **Sonraki tur:** Bu belgedeki macOS ve iOS BLOCKED hükümleri, D-6 ve web'deki geçici etiket final stabilization'da kapandı. Güncel hükümler [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md), ayrıntılar [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md).

Tarih: 2026-12-17/18. Görev: [FINAL-ACCEPTANCE-TASK.md](FINAL-ACCEPTANCE-TASK.md). Özet tablo: [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md). D-4/D-5/D-3: [D4-D5-RESOLUTION-REPORT.md](D4-D5-RESOLUTION-REPORT.md). Merge: [FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md).

Kanıtlar repo dışında, `~/dondurma-acceptance/final-acceptance/`:
- `android/`, `linux/`, `web/`
- `ci/` (runner artifact'ları)
- `d4/`, `d5/`
- `host/`
- `apk/`

## Adaylar

| | Journal | SQLite (bayrak açık) |
|---|---|---|
| kod | `feat/technical-hardening` `03c75ff` | `feat/indexed-storage` `7fbb61a` (lib/android/pubspec `2946894` ile aynı) |
| Android APK (test anahtarı `626a71ff…`) | `dondurma-acceptance-journal-03c75ff-release-arm64.apk`, sha256 `e5002337…8a348a` | `dondurma-acceptance-sqlite-7fbb61a-release-arm64.apk`, sha256 `54595941…db49273` |

Sonraki commit'ler:
- `a8dd9d7`: yalnız CI.
- `c2e364e`: yalnız test yoklaması.
- Bu raporlar: yalnız doküman.

Hiçbiri `lib/`, `android/` ya da `pubspec` dosyalarına dokunmuyor. APK'lar ve Linux ikilileri yukarıdaki kod commit'lerinden derlendi.

## Android (fiziksel cihaz, hedefli regresyon)

- **Cihaz:** Xiaomi Redmi Note 12 Pro 5G, Android 14 / HyperOS 2.0.
- **Paket:** yalnız `io.devopen.dondurma.acceptance`. Üretim paketi kurulu değildi, dokunulmadı.
- **Ekran ayarı:** sahibin istediği "şarjdayken ekran açık" korunuyor.
- **Önceki kampanyanın raporları:** `dondurma-final-android-acceptance-reports.zip`.

| kontrol | sonuç | kanıt |
|---|---|---|
| Yükseltme kurulumu 485a2f9 → 7fbb61a | 5K veri korundu, ilk açılış 1507 ms | `android/screenshots/upgrade-*` |
| D-4 | `istanbul`/`IĞDIR` kuralları doğru gizledi, yeniden başlatmada kalıcı | `android/d4-*` |
| D-5 | Çekmece → klavye → arama → çıkış sırası | `android/d5-device*.txt` |
| D-1 | 20 WARM yeniden oluşturma, aynı PID, döngü başına medyan +0,36 MB, c1→c20 +6,8 MB (PSS 300,7 → 307,5 MB) | `android/d1/` |
| D-2 | Yükle (gerçek seçici) → Save to device (4.594.006 B) → seçiciyle geri yükle (1056 ms) → dışa aktar: 1000/1000, içerik alanlarında 0 fark | `android/d2/` |
| Journal 03c75ff → SQLite 7fbb61a, 1K | Dışa aktarım öncesi/sonrası `identical: true`. 5 çevrimdışı açılış tam ("Saved copy ready"). 5 yeniden başlatma ve yeniden oluşturmada tek PID. Göç sonrası Journal yedeği geri yüklendi (278 ms) | `android/migration/m1000/` |
| Arka plan yenileme | Doğal WorkManager çalışması 23:51:55'te arayüzsüz süreçte (0 activity): `Worker result SUCCESS`, 3 feed GET 200. Zorlanan çalıştırma vadesi gelmediği için reddedildi | `android/bg/` |
| D-3 | Yeni sürümde ClassNotFound yok. Widget davranışı NOT TESTED | logcat |

Notlar:
- `identical: false` satırlarında içerik alanlarında 0 fark var. Fark, okunma sayısının çevrimdışı açılışlarla artmasıdır (1 → 7).
- D-4 ve D-5 cihazda yalnız SQLite APK'sında denendi.

## Linux (yerel, release, gerçek çalışma zamanı)

- **Ortam:** CachyOS, KDE.
- **Çalıştırma:**
  - Uygulama iç içe, başsız bir KWin'de (`kwin_wayland --virtual`) koştu. Sahibin masaüstüne dokunulmadı.
  - Arayüz senaryoları XWayland üzerinden X11'de (`GDK_BACKEND=x11`) XTest ile sürüldü. KWin'in girdi izni sorusu geçici bir kwinrc ile (`XwaylandEisNoPrompt`) kapatıldı.
  - Migrasyon sürücüsü Wayland-native koştu.
- **Veri izolasyonu:** HOME ve tüm XDG dizinleri geçiciydi. Sahibin `~/Documents` altındaki gerçek uygulama verisinin ad, boyut ve zaman damgası önce ve sonra aynı (`linux/owner-data-*.txt`).

| senaryo | sonuç |
|---|---|
| Temiz kurulum, ilk pencere | 582 ms (ilk eşlenen pencere; ilk kare ölçülmedi) |
| Tekrarlanan açılış ×5 | Pencere 465–486 ms. Kapanış (pencere kapat) 417–822 ms, geride süreç yok |
| Tek örnek | Çalışırken ikinci açılış pencere açmadan çıkış kodu 0 ile çıktı, ilki çalışmaya devam etti. Var olan pencereyi öne getirme yok |
| Journal → SQLite (release ikilileri, sürücü) | 1K: 1,0 sn, 1000 kayıt. 5K: 14,0 sn, 5000 kayıt. `integrity_check ok`, journal kaldırıldı, yeniden başlatmada aynı anahtarlar, DB dosyası çıkışta serbest |
| Gerçek SQLite etkinleşmesi | `user_version 1`, `activated 1` |
| Yedekten geri yükleme (GTK seçici) | Kurallar ve abonelikler. 1K yer imi → 1017 kayıt. 5K → 5017 kayıt. `integrity ok` |
| Abonelik ve yenileme | 3 fixture feed'i 200/304 |
| Anahtar kelime (D-4) | "İSTANBUL…" ve "Iğdır…" gizli |
| Makale açma, çevrimdışı okuma | Yer imli makale "Saved copy ready", 1/1000 (bağlantı çözülemeyen bir adres, ağ kesilmedi) |
| Etiket | Sağ tık → Tags → kaydet → `linuxtag` süzgeci. Yeniden başlatmada kalıcı |
| Arama, Ctrl+F, Escape, odak okuma modu | Çalıştı (D-5 bölümü) |
| Pencere boyutu | 760×540 ve 400×700'de mobil düzene geçti, sorgu korundu. Büyütünce masaüstü düzeni geri geldi |
| Dışa aktarım (GTK kaydet) | 4.594.857 B, 1000 yer imi, 3 abonelik, kurallar |
| Önbellek temizleme | 17 geçici kayıt silindi, 5000 yer imi kaldı |
| Fabrika ayarları | 0 canlı kayıt, karşılama ekranı |
| Kaynak kullanımı | Boşta CPU %0,0–0,1. 1K ile yeniden açılışta RSS 332 MB, PSS 212 MB. 5K geri yükleme sırasında tepe RSS 573,6 MB, en yüksek CPU %135. Wayland-native: 5K sonrası RSS 389–410 MB |

Denenmeyenler:
- Sıralama ve kategori seçimi (UI'da).
- Ctrl+N ve Ctrl+, kısayolları.
- Unicode veri yolu (XTest yalnız ASCII yazıyor).
- Ağ gerçekten kesilerek çevrimdışı okuma.

5K geri yüklemenin süresi ölçülmedi, örnekleyici çöktü. Yalnız tepe değerler geçerli.

## Windows (GitHub runner VM, fiziksel makine değil)

- **Çalıştırma:** `windows-latest` üzerinde gerçek release ikilileri, `Desktop builds`, `runtime_acceptance` girdisiyle, koşu `50149138555`.
- **İkili yolu:** Unicode bir dizin (`Dondurma Çevrimdışı İ`).
- **Veri:** `C:\Users\runneradmin\Documents`.
- **Kanıt:** `ci/run-50149138555/win/results.json` ve 3 ekran görüntüsü. Uygulama çizildi, karşılama ekranı göründü.
- **İkinci koşu:** `50154499713` da Windows'ta geçti.

| kontrol | sonuç |
|---|---|
| Temiz başlangıç | 15 sn sonra çalışıyor. RSS 187 MB, CPU %0,3 |
| Tek örnek | İkinci örnek çıkış kodu 0 ile çıktı, ilki çalışıyor |
| `sqlite3.dll` paketlendi | evet |
| Journal → SQLite | 1K: 3,1 sn. 5K: 19,3 sn. `integrity ok`, journal kaldırıldı |
| Kapanış | WM_CLOSE ile (uygulamanın kendi kapanışı) |
| Yeniden başlatma | Aynı anahtar özeti |
| Dosya kilidi ve handle bırakma | Çıkıştan sonra DB yeniden adlandırılabildi |
| Host testleri (bayrak açık) | `sqlite_platform`, `storage_contract`, `indexed_migration`, `indexed_backend_identity`, `indexed_worker_lifecycle`, `app_backup_file`, `keyword_rules`: geçti |

Denenmeyenler:
- Yedek dosya seçimi (UI).
- Unicode veri yolu (yalnız ikili yolu Unicode).
- Tek örnek etkinleştirme ve odak.
- Arayüz senaryoları.

Hüküm: PASS WITH LIMITATIONS.

## macOS (GitHub runner VM)

**BLOCKED.** Gerçek uygulama macOS'ta hiç çalıştırılamadı:
- `runtime-macos` işi 2026-12-17/18 boyunca dört dispatch'te dört kez denendi.
- Üçünde GitHub macOS runner'ı kapasite yüzünden alınamadı ("not acquired … capacity constraints").
- Alınabilen tek koşuda (`50149138555`) iş, çalışma zamanı adımına gelmeden host testlerinde düştü. `indexed_worker_lifecycle_test`'in 13 testi başarısızdı.
  - **Neden:** testin "bağlantı kapalı" yoklaması WAL dosyasının silinmesine bakıyordu. Apple'ın sistem SQLite'ı WAL'ı son kapanıştan sonra da tutuyor (persistent WAL).
  - **Düzeltme:** yoklama, WAL modundan çıkmayı deneyerek karar verecek şekilde değiştirildi (`c2e364e`). SQLite buna yalnız tek bağlantıya izin veriyor. Açık bir bağlantıyı yakaladığını kanıtlayan yeni bir test eklendi.
  - **Doğrulama:** değişiklik Linux'ta ve bayrak açıkken 14/14 geçiyor. macOS'ta henüz doğrulanmadı.
  - Bu bir test varsayımı düzeltmesidir, ürün kodu değişmedi. Assertion zayıflatılmadı: koruma testi açık bir bağlantıda başarısız olmayı şart koşuyor.

Önceki CI'da yalnız derleme ve host testi var: `macos-sqlite` ve `Desktop builds/macos`.
- Release derlemesi alındı.
- `PrivacyInfo.xcprivacy` pakette ve `plutil -lint` geçiyor.
- Pakette kendi SQLite'ı yok (sistem SQLite).
- `sqlite_platform`, `storage_contract`, `indexed_migration` ve `indexed_backend_identity` testleri macOS host'unda geçti.

Bunlar çalışma zamanı kanıtı değildir. Son CI turundaki tekrar denemenin sonucu Türkçe son raporda.

## iOS Simulator (GitHub runner VM)

**BLOCKED.** Simülatör yalnız debug derleme çalıştırır. Release ve fiziksel iOS cihazı yok.

İlk koşu (`50140429576`):
- **Clean start:** uygulama kuruldu ve açıldı.
  - Ekranda açılış görüntüsü ve "Dondurma RSS Reader would like to send you notifications" sorusu vardı (`ci/run-50140429576/runtime-acceptance-ios-simulator/ios-clean-start.png`).
  - Konteynerde Hive kutuları oluştu (`Documents/settings.hive` vb.).
- **1000 yer imi tohumlanıp yeniden açıldı:** 300 sn içinde SQLite veritabanı oluşmadı.
  - Gözlem: izin sorusu yanıtlanmadan arayüz başlamıyor (D-6, [D4-D5-RESOLUTION-REPORT.md](D4-D5-RESOLUTION-REPORT.md)).
  - Neden doğrulanmadı.
- **PrivacyInfo:** `plutil -lint` geçti.

İkinci deneme (`50154499713`): izni önceden vermek için gereken `applesimutils`, Homebrew tarafından "untrusted tap" diye reddedildi. Üçüncü taraf araç zorla kurulmadı.

Kalan ve denenmeyenler:
- SQLite etkinleşmesi
- migrasyon
- yer imi koruması
- çevrimdışı açma
- yedek ve seçici
- arka plan ve ön plan
- widget

## Web (yerel, release, izole tarayıcı profili)

- **Derleme:** `flutter build web --release --dart-define=DONDURMA_INDEXED_STORAGE=true`. Pakette SQLite ya da wasm yok, web Hive arka ucunu kullanıyor.
- **Firefox:** iç içe oturumda, geçici profil, X11.

| kontrol | sonuç |
|---|---|
| Açılış | Karşılama ekranı |
| Ayar kalıcılığı | Karşılama geçildi, tarayıcı yeniden açılınca kalıcı |
| Yedekten geri yükleme | GTK seçici, 1000 yer imi |
| Yer imleri ve sayfa yenileme | F5 sonrası kalıcı |
| Arama | "Article 42" süzüldü |
| Konsol | Uygulamadan hata yok. Firefox'un kendi bir `console.warn` iletisi var |

Gözlem: geri yüklemeden hemen sonra yer imlerinde geçici "Could not save" etiketi görünüyor, yenileyince kayboluyor (P3).

Chromium:
- Etkileşimli Chromium bu ortamda sayfayı hiç istemedi.
- Headless Chromium varlıkları yükledi ama yalnız açılış görüntüsü çıktı.
- Chromium NOT TESTED.

Denenmeyenler:
- Dışa aktarım.
- CORS altında feed okuma (fixture sunucusu CORS başlığı vermiyor).
- Ayar değiştirme.

## SQLite migrasyonu ve veri bütünlüğü (özet)

| platform | 1K | 5K | bütünlük |
|---|---|---|---|
| Android (cihaz, içerik alanları) | `identical: true`, 5 kesinti turu önceki kampanyada | önceki kampanyada `identical` | 0 fark |
| Linux (release) | 1000/1000 | 5000/5000 | `integrity_check ok`, aynı anahtar özetleri |
| Windows (VM) | 1000/1000 | 5000/5000 | Linux ile aynı anahtar özetleri (`f28e175c…`, `b07596f7…`) |
| macOS / iOS | çalışma zamanında doğrulanmadı | | |

## Ortam erişimi

- Yerelde Windows, macOS ve iOS yok (VM, SSH hostu, Wine yok).
- Sahibin onayıyla GitHub'ın barındırdığı runner'lar kullanıldı: yalnız `workflow_dispatch`, yayın yok.
- macOS runner'ları 2026-12-17/18'de kapasite yüzünden defalarca alınamadı (iOS ve macOS işlerinde toplam 7 iptal).
