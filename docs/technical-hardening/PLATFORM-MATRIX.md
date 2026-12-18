# Platform doğrulama matrisi

[Teknik sağlamlaştırma dizini](README.md) · [Masaüstü uyumluluğu](../development/desktop-compatibility.md) · [Ham denetim](appendix/lifecycle-platform-raw.md)

## Phase 5 durumu (2026-12-12)

Bu bölüm günceldir; Phase 4 bölümü ve aşağıdaki Phase 1 tablosu tarihsel kayıttır. Son CI kimlikleri [PHASE5-FINAL-REPORT.md](PHASE5-FINAL-REPORT.md) §14'te.

| Platform | Varsayılan derleme (journal) | SQLite derlemesi (`DONDURMA_INDEXED_STORAGE=true`) | Çalışma zamanı | Karar |
|---|---|---|---|---|
| Linux | CI: analyze, tam suite, release | CI: tam suite bayrak açık; SQLite platform testi (3.54.1); release; paketteki `libsqlite3.so` | CI: derlenen release uygulaması xvfb'de 40 s ayakta kaldı, etkin SQLite arşivi oluşturdu (`user_version 1`, `activated 1`), journal yok. Yerelde masaüstü penceresi açılmadı (kural) | READY WITH LIMITATIONS (görsel etkileşim yok) |
| Windows | CI: journal/kilit testleri, release | CI: SQLite platform (3.54.1), sözleşme, göç, arka uç kimliği testleri (61/61); release; `sqlite3.dll` paketlendi | Çalıştırılmadı | CHANGED, NOT VERIFIED (çalışma zamanı) |
| macOS | CI: journal/kilit testleri, release, gizlilik bildirimi | CI: sistem SQLite 3.51.0 ile platform, sözleşme, göç, kimlik testleri (61/61); release; pakette kendi SQLite'ımız yok; gizlilik bildirimi pakette | Çalıştırılmadı | NOT VERIFIED (çalışma zamanı) |
| Android | CI: release APK/AAB (geçici anahtar), JDK 17 lint | CI: aynısı bayrak açık; üç ABI'de `libsqlite3.so` (~1,7 MB); emülatörde profil derlemesi | Emülatör (x86_64, Android 17): kare, bellek, açılış ölçümleri; fiziksel cihaz yok | READY WITH LIMITATIONS (yalnız emülatör) |
| iOS | CI: unsigned derleme, gizlilik bildirimi | CI: unsigned derleme bayrak açık; kendi SQLite'ımız yok | Çalıştırılmadı | NOT VERIFIED |
| Web | — | CI: bayrak açıkken de derleniyor (SQLite yok, Hive arka ucu) | Çalıştırılmadı | NOT VERIFIED (çalışma zamanı) |

Phase 5'te native runner'larda bulunan iki hata:
- **Windows:** açık kalan journal log tutamağı, kenara alma `rename`'ini engelliyordu.
- **macOS:** sistem SQLite'ı `-shm`'siz WAL veritabanını salt okunur açamıyordu.

İkisi de düzeltildi ve sonraki CI koşusunda yeşil. Ayrıntı: [FINAL-MIGRATION-VERIFICATION.md](FINAL-MIGRATION-VERIFICATION.md).

## Phase 4 durumu (2026-12-11)

Tarihsel kayıt.

CI koşuları `workflow_dispatch` ile, dalın tam commit'inde. Hiçbir iş yayın yapmaz (imza ve store adımları secret'a bağlı ve dallarda koşmaz).

| Platform | Analyze | Testler | Derleme | Çalışma zamanı | Karar |
|---|---|---|---|---|---|
| Android | PASS | Host testleri PASS | CI: `android-release-jdk17` PASS (lint açık, test anahtarı). Yerel arm64 profile APK | **Emülatör** (x86_64, profil): açılış, kaydırma, makale açma, 5.000'lik arşivle journal ve indeksli göç ([UX raporu](USER-EXPERIENCE-PERFORMANCE.md)). Fiziksel cihaz yok | Emülatörde doğrulandı; cihazda NOT VERIFIED |
| iOS | PASS | — | CI: `ios-unsigned` PASS; gizlilik bildirimi `Runner.app` içinde doğrulandı | NOT VERIFIED (simülatör / cihaz yok) | Derleme doğrulandı |
| macOS | PASS | CI'da journal + native kilit testleri PASS | CI: PASS; gizlilik bildirimi pakette doğrulandı | NOT VERIFIED | Derleme + test doğrulandı |
| Windows | PASS | CI'da journal + native kilit testleri PASS (adillik düzeltmesi `e908ac3` sonrası) | CI: PASS (`26d4cc9` dahil: tek-örnek pencere bulma) | NOT VERIFIED (Windows makinesi yok) | Derleme + test doğrulandı; tek-örnek devri çalıştırılmadı |
| Linux | PASS | Tam suite PASS yerelde. CI `26d4cc9`: 1. deneme adillik testinde FAIL, yeniden çalıştırma PASS | CI: PASS | Pencere açılmadı | Derleme + test doğrulandı; bir test yük altında olasılıksal |
| Web | PASS | — | Derlenmedi | — | Kapsam dışı |

`feat/indexed-storage` aynı matrisi taşır, ek olarak:

- iOS ve macOS'ta SQLite sistem kütüphanesinden gelir (`hooks.user_defines`); Android, Linux ve Windows'ta paketle gelen `libsqlite3`. arm64 APK'ya etkisi +1,73 MB yerel kütüphane; Dart kodu bayrak kapalıyken ağaçtan atılıyor ([ham](benchmarks/phase4/android/apk_size_arm64_profile.txt)).

İki dalda da bilinen CI kararsızlığı: `journal_visibility_test` "a stream of writers does not starve a reader" Linux CI'da tam suite yükü altında bir kez başarısız oldu (`26d4cc9`, koşu `48676860468`). Yerelde 20/20. Ayrıntı: [JOURNAL-INTEGRITY-REPORT.md](JOURNAL-INTEGRITY-REPORT.md).

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

Ortam: Linux x86_64 geliştirici makinesi. Kullanıcı aynı makinede çalıştığı için **hiçbir uygulama penceresi açılmadı** ve cihaz/emülatör oturumu yapılmadı; "Runtime" sütunu bu yüzden hiçbir platformda doğrulanmadı. Branch push edilmediği için macOS/iOS/Windows derlemeleri GitHub Actions'ta çalıştırılamadı.

| Platform | Analyze | Tests | Debug Build | Release Build | Runtime | Verdict |
|---|---|---|---|---|---|---|
| Android | PASS (ortak) | PASS (host; platform kanalları mock) | PASS — yerel, AGP 9.3.2 | PASS — yerel APK 77,9 MB + AAB 75,5 MB, **test anahtarı** (üretim imzası değil); CI'da JDK 17 lint yolu doğrulanmadı | NOT VERIFIED | Derleme doğrulandı; CI ve cihaz doğrulaması BLOCKED |
| iOS | PASS (ortak) | — | NOT BUILT (macOS/Xcode yok) | NOT BUILT — CI'da store preflight'a bağlı, secret'lar eksik | NOT VERIFIED | BLOCKED |
| macOS | PASS (ortak) | — | NOT BUILT | NOT BUILT — son CI koşusunda runner atanmadı (CANCELLED) | NOT VERIFIED | BLOCKED |
| Windows | PASS (ortak) | — | NOT BUILT (Linux host'ta Windows hedefi derlenemez) | Başlangıçta CI PASS (`36636e6`); bu branch için koşulmadı | NOT VERIFIED | Bu branch için doğrulanmadı |
| Linux | PASS (ortak) | PASS — 12 masaüstü widget testi artık linux varyantıyla gerçekten koşuyor, 10'u açıkça atlanmış (bkz. TEST-REPORT) | — | PASS — yerel `flutter build linux --release`, bundle 37 MB | NOT VERIFIED (pencere açılmadı) | Derleme doğrulandı |
| Web | PASS (ortak) | — | NOT BUILT | NOT BUILT | NOT VERIFIED | Kapsam dışı: CI web derlemesi yapmıyor ve masaüstü/mobil öncelikli; `web/` dizini mevcut ama desteği belgelenmemiş |

Bu branch'teki native-etkili değişiklik yalnız Android build aracı (AGP 9.3.2). Dart değişiklikleri platformdan bağımsız; Apple tarafında Swift Package Manager yapılandırmasına dokunulmadı.

## Masaüstü: düzeltilen

- İkinci örnek (TH-024) düzeltildi: Dart depolama kilidi tüm masaüstlerinde Hive'dan önce; native devir Linux (tekil `GApplication`), Windows (named mutex), macOS (`NSRunningApplication`). Kilit Linux'ta süreç testli; devirler cihazda denenmedi, Windows/macOS yalnız CI derlemesi. Ayrıntı: [desktop-compatibility.md](../development/desktop-compatibility.md#single-instance).

## Masaüstü bulguları (DEFERRED)

- Kısayollar açılışta odak olmadan çalışmayabilir; pencere kaydı çıkışta flush edilmiyor (TH-036, PLAUSIBLE).
- "Explorer demotes to a drawer below the pin breakpoint" ve "Focus Read Mode toggles and Escape exits it" testleri linux'ta başarısız: gerçek hata mı test mi, masaüstünde çalıştırılarak belirlenmeli.

## Eksik platform özellikleri (fizibilite)

| Özellik | Uygulanabilir mi | Bağımlılık | İzin | Gizlilik / boyut | Not |
|---|---|---|---|---|---|
| Masaüstü sistem tepsisi | Evet | `tray_manager` / `system_tray` | Yok | Küçük | Önce tek-örnek devri gerekir |
| Uygulama kapanınca arka planda yenileme | Kısmen | Tepside yaşayan süreç ya da OS zamanlayıcısı (systemd user timer, Task Scheduler, launchd) | Linux/Windows yok; macOS login item | Arka plan daemon'u eklemek ürün kararı | Zorunlu daemon eklenmedi |
| Windows gömülü WebView | Evet | `webview_windows` (WebView2 runtime) | Yok | WebView2 çoğu Windows'ta yüklü; yoksa ~100+ MB runtime | Büyük bağımlılık; eklenmedi |
| Linux gömülü WebView | Zayıf | WebKitGTK tabanlı eklentiler olgun değil | Yok | Dağıtım bağımlılığı | Harici tarayıcı fallback'i sürmeli |
| Masaüstü bildirimleri | Evet (kısmen var) | `flutter_local_notifications` linux/windows paketleri zaten bağımlılıkta | macOS izin | — | Platform başına kurulum testleri yok |
| iOS paylaşım uzantısı | Evet | Native extension + App Group | Yok | Uzantı asla Hive açmamalı (tek yazıcı kuralı) | Ayrı iş |
| TTS güvenilirliği | Mevcut | vendored `flutter_tts` | — | — | Platform matrisi testlerde var (`article_speech_test`) |

Bu özelliklerin hiçbiri bu sprintte eklenmedi.
