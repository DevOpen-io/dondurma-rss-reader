# Başlangıç durumu (baseline)

[Teknik sağlamlaştırma dizini](README.md)

Tüm ölçümler 2026-12-10'da, temiz bir `git worktree` içinde `main` @ `36636e6d5710d38860a12e3541bf715aebc125e5` (sürüm `1.8.0+23`) üzerinde alındı. Ana çalışma ağacındaki commit edilmemiş `pubspec.lock` değişikliği (toplu bağımlılık yükseltmesi; bu çalışmanın parçası değil) ölçümlere karışmasın diye baseline ayrı worktree'de alındı.

## Ortam

| Alan | Değer |
|---|---|
| OS | Linux 7.3.7-2-cachyos (x86_64) |
| CPU | 13th Gen Intel Core i7-13650HX, 20 mantıksal çekirdek |
| RAM | 30 GiB |
| Flutter | 3.50.2 (stable) — CI'daki `FLUTTER_VERSION` ile aynı |
| Dart | 3.14.2 |
| Android JDK (yerel) | Android Studio JBR, OpenJDK 25 |
| Android JDK (CI) | Temurin 17 |

Not: çalışma başında yerel SDK 3.47.8 idi; `pub get --enforce-lockfile` ve `flutter analyze` (`ScrollCacheExtent` yok) bu sürümde başarısız oldu. Kullanıcı SDK'yı 3.50.2'ye güncelledikten sonra tüm ölçümler yeniden alındı; aşağıdaki değerler 3.50.2'ye aittir.

## Kalite kapıları

| Komut | Sonuç |
|---|---|
| `flutter pub get --enforce-lockfile` | PASS |
| `dart format --output=none --set-exit-if-changed lib test` | **FAIL (önceden var)** — 241 dosyadan 36'sı formatsız. Bu çalışma yalnız yeni dosyaları ve kendi eklediği bölgeleri formatlar; toplu yeniden formatlama ilgisiz diff üreteceği için yapılmadı. |
| `flutter analyze` | PASS — 0 issue |
| `flutter test --coverage` | PASS — 1.104 başarılı, 0 başarısız, 0 skipped; 53,5 s (JSON reporter `time`) |
| Satır kapsamı (lcov) | %75,42 (10.982 / 14.561 satır) |

## Kod metrikleri

| Metrik | Değer |
|---|---:|
| `lib/` Dart dosyası | 135 |
| `lib/` satır (üretilmiş `app_localizations*` hariç) | 34.536 |
| `test/` `*_test.dart` dosyası | 103 |
| `test/` satır | 27.907 |
| `lib/providers/feed_provider.dart` satır | 2.179 |
| `FeedProvider` içinde `notifyListeners()` çağrı noktası | 27 |
| `FeedProvider` import sayısı | 37 |

## Platform build durumu (başlangıç)

| Hedef | Yerel | CI (HEAD 36636e6, 2026-12-09) |
|---|---|---|
| Android debug APK | — | PASS (`CI and store releases` / `ci-apk`) |
| Android release APK (test anahtarı) | PASS — 77,9 MB, JDK 25 | **FAIL** — `Publish GitHub release` / `apk`: Lint `NoSuchMethodError` (`JavaDocParser.parseDataItem`) |
| Store preflight | — | **FAIL** — 7 store secret'ı eksik |
| Linux release | — | PASS |
| Windows release | — | PASS |
| macOS | — | CANCELLED — runner hiç atanmadı ("not acquired by Runner … capacity") |
| iOS store build | — | SKIPPED (preflight'a bağlı) |

Yerel release APK, depoya girmeyen, 2 gün geçerli atılabilir bir test anahtarıyla (`CN=LOCAL TEST KEY - NOT FOR RELEASE`) üretildi; yalnız derleme + lintVital doğrulamasıdır, üretim imzası değildir.

## Ham veriler

- Test JSON çıktısı ve lcov dosyası oturum scratchpad'inde tutuldu; özet değerler bu sayfada.
- Benchmark ham sonuçları: [benchmarks/baseline.json](benchmarks/baseline.json).
