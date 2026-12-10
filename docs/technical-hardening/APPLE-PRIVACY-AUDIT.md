# Apple gizlilik bildirimi denetimi (Phase 4 L)

[Teknik sağlamlaştırma dizini](README.md) · [Platform matrisi](PLATFORM-MATRIX.md)

## Kaynak

Apple'ın resmî belgeleri (DocC JSON uç noktalarından okundu, 2026-12-11):

- *Privacy manifest files*
- *Describing use of required reason API*
- TN3183

Kullanılan kurallar, Apple'ın ifadeleriyle:

- "For each executable or dynamic library in an app that uses a required reason API, the bundle that includes the executable or dynamic library needs to include a privacy manifest file that reports the API."
- "Starting May 1, 2024, apps that don't describe their use of required reason API in their privacy manifest file aren't accepted by App Store Connect."
- **Dosya zaman damgası kategorisi** (`NSPrivacyAccessedAPICategoryFileTimestamp`): `stat`, `fstat`, `fstatat`, `lstat`, `getattrlist…`, `FileAttributeKey.modificationDate` …
  - Gerekçe **C617.1**: "Declare this reason to access the timestamps, size, or other metadata of files inside the app container, app group container, or the app's CloudKit container."
- **Disk alanı kategorisi** (`NSPrivacyAccessedAPICategoryDiskSpace`): `statfs`, `statvfs`, `fstatfs`, `fstatvfs`, `volumeAvailableCapacityKey` …
  - Gerekçe **E174.1**: "Declare this reason to check whether there is sufficient disk space to write files, or to check whether the disk space is low so that the app can delete files when the disk space is low. The app must behave differently based on disk space in a way that is observable to users."

## Denetim

| Kod | Gerekçeli API | Bulgu | Karar |
|---|---|---|---|
| Uygulamanın Dart kodu | Dosya zaman damgası | `File.lastModified()`: medya havuzunda eski geçici dosyaları ayıklama ([`article_media_store.dart`](../../lib/services/article_media_store.dart)) ve eski bir kilit dosyasının yaşını okuma. Hepsi uygulama kapsayıcısındaki dosyalar | **Beyan edildi: `C617.1`** (iOS ve macOS `Runner`) |
| Uygulamanın Dart kodu | Disk alanı | Yok | — |
| Uygulamanın Dart kodu | `UserDefaults`, sistem açılış süresi, etkin klavyeler | Doğrudan kullanım bulunmadı (Hive kendi dosyalarını kullanır) | Beyan yok |
| Yerel `lifecycle` kütüphanesi (`native/lifecycle`) | Disk alanı (`statvfs`) | Phase 3'te eklendi. Apple'da **derlenmiyor**: `#if defined(__APPLE__)` ile `-ENOSYS` döner, sorgu yapılmaz. `flock`, `fsync`, `open` gerekçeli listede değil | Beyan gerekmiyor. Kütüphanenin kendi paketinde gerekçeli API yok |
| `sqlite3` (yalnız `feat/indexed-storage`) | Dosya zaman damgası (`fstat` vb., SQLite'ın kendi dosyalarında) | Paket, Apple için hazır bir `libsqlite3.dylib` paketler ve bir bildirim içermez | **Apple'da sistem SQLite'ı seçildi** (`hooks.user_defines.sqlite3.source: {ios: system, macos: system}`). Uygulama Apple'ın kendi kütüphanesini yükler; paketlenen bir SQLite ikilisi olmaz |
| Flutter motoru ve eklentiler | — | Kendi bildirimleri onların sorumluluğunda. Bu denetimde tek tek doğrulanmadı | Doğrulanmadı |

**Disk alanı sorgusunu Apple'da geri açma değerlendirmesi:**

- Uygun gerekçe `E174.1`, ama "the app must behave differently based on disk space in a way that is observable to users" şartı var.
- Bizim kullanımımız (sıkıştırmayı ve göçü yer yokken reddetmek) kullanıcıya görünür bir davranış değil.
- Görünür bir uyarı eklemek bu çalışmanın kapsamı dışında.
- Bu yüzden sorgu Apple'da kapalı kaldı. Dolu diskte yazım yine güvenli şekilde başarısız olur (ENOSYS → "bilinmiyor" → reddetme yok).

## Bildirim

[`ios/Runner/PrivacyInfo.xcprivacy`](../../ios/Runner/PrivacyInfo.xcprivacy) ve [`macos/Runner/PrivacyInfo.xcprivacy`](../../macos/Runner/PrivacyInfo.xcprivacy):

- `NSPrivacyTracking` = false, `NSPrivacyTrackingDomains` = [] (takip yok).
- `NSPrivacyCollectedDataTypes` = []. Uygulama yerel öncelikli; analitik ve reklam yok. Feed istekleri kullanıcının seçtiği kaynaklara gider ve bir veri toplama değildir. Bu değerlendirme Apple'ın veri türü listesiyle tek tek karşılaştırılmadı.
- `NSPrivacyAccessedAPITypes` = [FileTimestamp: `C617.1`].

Dosyalar Xcode projelerine `Runner` hedefinin kaynakları ("Copy Bundle Resources") olarak eklendi.

## Doğrulama

| Ne | Nasıl | Durum |
|---|---|---|
| Plist geçerli | `plistlib` (yerelde) | geçti |
| iOS paketinde var | `branch-verify` → `ios-unsigned`: `test -f build/ios/iphoneos/Runner.app/PrivacyInfo.xcprivacy` + `plutil -lint` | CI sonucunda (PLATFORM-MATRIX) |
| macOS paketinde var | `desktop-build` → `macos`: `…/Contents/Resources/PrivacyInfo.xcprivacy` + `plutil -lint` | CI sonucunda |
| App Store kabulü | **Doğrulanmadı.** İmzasız derleme ve dosyanın varlığı, App Store Connect'in kabul ettiğini kanıtlamaz; gönderim bu çalışmada yetkili değil | NOT VERIFIED |
| Eklenti/motor bildirimleri | Tek tek açılmadı | NOT VERIFIED |
