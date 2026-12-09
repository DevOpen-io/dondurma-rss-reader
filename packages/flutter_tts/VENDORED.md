# Vendored flutter_tts

Copy of [flutter_tts](https://pub.dev/packages/flutter_tts) **4.2.5** (MIT, see
`LICENSE`), wired in through `dependency_overrides` in the app `pubspec.yaml`.

## Why

flutter_tts 4.2.5, the latest release, ships no `Package.swift` for iOS or
macOS. Flutter then falls back to CocoaPods for that plugin, which forces a
Podfile into the iOS and macOS projects. This copy adds
Swift Package Manager support so iOS and macOS build with SPM only, without a
Podfile.

## What changed from 4.2.5

Layout and manifests only; no behaviour changes. Follows the open upstream PR
[#651](https://github.com/dlutton/flutter_tts/pull/651) (see also
[#662](https://github.com/dlutton/flutter_tts/pull/662) for iOS and
[#655](https://github.com/dlutton/flutter_tts/pull/655) for macOS):

- `ios/Classes/*.swift` → `ios/flutter_tts/Sources/flutter_tts/`, and
  `macos/Classes/FlutterTtsPlugin.swift` → `macos/flutter_tts/Sources/flutter_tts/`.
- Added `ios/flutter_tts/Package.swift` and `macos/flutter_tts/Package.swift`.
- iOS: removed the Objective-C registration shim (`FlutterTtsPlugin.h/.m`) and
  renamed the Swift class `SwiftFlutterTtsPlugin` → `FlutterTtsPlugin` so it
  matches `pluginClass` (an SPM target cannot mix Objective-C and Swift).
- Podspecs point at the new source paths; the iOS podspec minimum is 12.0.
- Dropped `example/`, `test/`, `gen/` and the empty `ios/Assets/`.

Dart, Android, Windows and web code is unchanged.

## Removing

Once an upstream flutter_tts release ships `Package.swift` for iOS and macOS:

1. Delete `packages/flutter_tts/`.
2. Remove the `flutter_tts` entry from `dependency_overrides` in `pubspec.yaml`
   and bump the `flutter_tts` constraint to that release.
3. Run `flutter pub get` and `flutter build ios --no-codesign`; check that no
   `ios/Podfile` or `macos/Podfile` is generated.
