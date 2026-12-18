# CI ve release hattı analizi

[Teknik sağlamlaştırma dizini](README.md) · [Release rehberi](../operations/releases.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

Hiçbir şey push edilmedi; release, tag, sürüm artışı ya da store gönderimi yapılmadı. CI sonuçları GitHub Actions'tan `gh run view` ile okundu.

## Başlangıç CI durumu (HEAD `36636e6`, 2026-12-09)

| Workflow / iş | Sonuç | Kök neden |
|---|---|---|
| `CI and store releases` (main push) — `checks`, `ci-apk` | PASS | — |
| `CI and store releases` (tag `v1.8.0`) — `preflight` | FAIL | 7 store secret'ı eksik (aşağıda). `android-build`, `ios-build`, submit ve `github-release` işleri buna bağlı olduğu için SKIPPED. |
| `Publish GitHub release` — `preflight`, `linux`, `windows` | PASS | — |
| `Publish GitHub release` — `apk` (imzalı) | FAIL | Android Lint çökmesi (TH-002). İmza secret'ları mevcut: keystore çözüldü ve doğrulandı, hata sonraki `lintVitalAnalyzeRelease` adımında. |
| `Publish GitHub release` — `macos`; `Desktop builds` — `macos` | CANCELLED | Runner hiç atanmadı: "The job was not acquired by Runner of type hosted even after multiple attempts" + macOS arm64 kapasite uyarısı. Hiçbir adım çalışmadı; kod hatası değil. |
| CodeQL | PASS | — |

## TH-002 — Android release lint çökmesi

**Belirti:** `AndroidLintWorkAction` → `Unexpected failure during lint analysis of FileUtils.java` (`file_selector_android`), yığın tepesinde `NoSuchMethodError: JavaDocParser.parseDataItem(JavaDocParser.kt:117)`. Yığındaki `Thread.java:840` ve workflow'daki `actions/setup-java` → Temurin **17**.

**Kök neden:** `bba9949` AGP'yi 9.0.1 → 9.3.1'e yükseltti. AGP 9.3.0/9.3.1 ile gelen intellij-core `JavaDocParser`, JDK 21 API'si `java.util.List.removeLast()` çağırıyor; JDK 17 çalışma zamanında bu metod yok. Kanıt:

- CI günlüğü (run 48338289119, `apk`, 15:43:03): `Message: 'java.lang.Object java.util.List.removeLast()'` — `NoSuchMethodError`'ın eksik metodu.
- AGP sürüm notları (developer.android.com/build/releases/agp-9-3-0-release-notes), 9.3.2 → Lint: "[Issue #522845800] AGP 9.3 lint crashes on JDK 17 --- NoSuchMethodError: java.util.List.removeLast() in bundled intellij-core JavaDocParser". 9.3.1 için: "No public issues were marked as fixed". AGP 9.3 uyumluluk tablosunda JDK minimum 17. (Sayfada 9.3.3 da var; en küçük değişiklik olarak 9.3.2 seçildi.)

**Yeniden üretme:** Yerelde üretilemedi: yerel Android JDK'sı Android Studio JBR (OpenJDK 25), `removeLast()` orada var. Baseline worktree'de (`36636e6`) atılabilir test anahtarıyla `flutter build apk --release` lintVital dahil başarılı oldu (77,9 MB). Bu yüzden NOT REPRODUCED LOCALLY; kanıt CI günlüğü + sürüm notu.

**Değerlendirilen seçenekler:**

| Seçenek | Karar |
|---|---|
| AGP 9.3.1 → 9.3.2 (patch) | **Seçildi** (`2a0469d`). En küçük değişiklik, hatayı kaynağında düzeltir, lint açık kalır. |
| CI JDK'sını 17 → 21 | Geçerli bir alternatif; daha geniş etki (tüm Gradle/Kotlin derlemesi). Gerekirse ikinci adım. |
| Lint'i kapatmak / `checkReleaseBuilds false` / `abortOnError false` | Reddedildi (kural gereği). |

**Doğrulama (yerel, AGP 9.3.2, JDK 25, test anahtarı):** `flutter build apk --release` ✓ (77,9 MB), `flutter build appbundle --release` ✓ (75,5 MB), `flutter build apk --debug` ✓. Bunlar **imzası üretim anahtarı olmayan** derleme doğrulamalarıdır; üretim imzalı artifact değildir. JDK 17 yolu ancak CI'da doğrulanabilir; branch push edilmeden **PARTIALLY FIXED / CI doğrulaması BLOCKED**.

Test anahtarı: depo dışında, oturum scratch dizininde, 2 gün geçerli, `CN=LOCAL TEST KEY - NOT FOR RELEASE`. Hiçbir secret loglanmadı ya da depoya yazılmadı.

## Store preflight — eksik secret'lar (BLOCKED)

`preflight` işi tag build'inde şu secret'ları istiyor ve eksik olanları adıyla listeleyip duruyor (değerleri asla basmıyor): `PLAY_SERVICE_ACCOUNT_JSON`, `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROFILE_BASE64`, `ASC_KEY_BASE64`, `ASC_KEY_ID`, `ASC_ISSUER_ID`.

Fail-closed davranış doğru; değiştirilmedi. Giderme (repo yöneticisi yapmalı; ayrıntılar [release rehberinde](../operations/releases.md)):

1. Play Console → API erişimi → yalnız bu uygulamaya "Release manager" yetkili service account; JSON anahtarı `PLAY_SERVICE_ACCOUNT_JSON` olarak (ham JSON).
2. Apple Distribution sertifikası `.p12` → base64 → `APPLE_CERTIFICATE_BASE64`, parolası `APPLE_CERTIFICATE_PASSWORD`.
3. App Store provisioning profili → base64 → `APPLE_PROFILE_BASE64`.
4. App Store Connect API anahtarı (`.p8`) → base64 → `ASC_KEY_BASE64`; `ASC_KEY_ID`, `ASC_ISSUER_ID`.
5. Secret'ları repo yerine bir `production` environment'ına koyup tag build'lerini o environment'a bağlamak, onaylı dağıtım için önerilir (mevcut workflow değiştirilmedi).

## Doğrulama aşamalarının ayrılması

Mevcut yapıda `android-build` ve `ios-build`, `preflight`'a bağlı; store secret'ları eksikken tag build'inde Android/iOS derleme doğrulaması da atlanıyor. `main` push'larında `checks` + `ci-apk` derlemeyi zaten doğruluyor, bu yüzden kod doğrulaması kaybolmuyor; yalnız *tag* build'inde "derleme geçti ama yayın secret'ı yok" ayrımı görünmüyor. Öneri (uygulanmadı, CI değişikliği push edilmeden sınanamaz): preflight'ı `build-preflight` (imza) ve `publish-preflight` (store) olarak ikiye bölmek, derleme işlerini yalnız birincisine bağlamak.

## Platform build matrisi

Bkz. [PLATFORM-MATRIX.md](PLATFORM-MATRIX.md).
