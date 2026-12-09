# App icon themes

`themes.py` builds the alternate launcher icons behind Settings > App icon from
`themes/<id>.png`. The default icon (its iOS/macOS AppIcon sets, the `ic_launcher*`
mipmaps, the adaptive XML and the splash) is hand-tuned by `build.py`/`splash.py`
and is never touched. Don't run `flutter_launcher_icons` or `flutter_native_splash`
for themes.

```bash
pip install pillow numpy          # once
python3 tool/icons/themes.py      # or: python3 tool/icons/themes.py <source_dir>
```

## Outputs (per theme id)

| Target | Path |
| --- | --- |
| iOS alternate icon (1024, opaque) | `ios/Runner/Assets.xcassets/AppIcon-<id>.appiconset/` |
| Android legacy icon | `android/app/src/main/res/mipmap-*/ic_launcher_<id>.png` |
| Android adaptive layers | `mipmap-*/ic_launcher_<id>_{foreground,background}.png`, `mipmap-anydpi-v26/ic_launcher_<id>.xml` |
| macOS Dock image (824/1024 grid, shadow) | `macos/Runner/Assets.xcassets/DockIcon-<id>.imageset/` |
| In-app picker preview (192 px) | `assets/app_icons/<id>.png` |

It also writes `assets/app_icons/default.png` from `assets/Logo.png`, the preview of the
default icon. Android themes have no `<monochrome>` layer, so Android 13 themed icons
show the coloured art.

## Swapping in the final 1024 px art

1. Export each theme as a **square, full-bleed, opaque** PNG (no baked corners;
   iOS and the launchers mask it). 1024×1024 is ideal; other sizes are rescaled.
2. Overwrite `tool/icons/themes/<id>.png`, keeping the file names:
   `disco`, `melting`, `midnight`, `winter`, `summer`, `breaking_news`, `pastel`,
   `retro_8bit`.
3. Run `python3 tool/icons/themes.py`, then look at the generated previews. Keep
   the main subject inside the centre ~66% so circular Android masks don't cut it.
4. Build iOS and Android once to check.

The current sources are 360 px placeholders with transparent rounded corners. The
script paints any pixel that isn't fully opaque from its nearest opaque neighbours,
then upscales. Opaque sources skip that step.

## Adding or removing a theme

Ids are permanent once shipped: each one is a saved setting, an Android alias, an
iOS icon name and an asset name. Use lowercase letters, digits and `_`. Then update:

- `appIconIds` in `lib/services/app_icon_service.dart`, plus a localized name
  (`appIcon<Name>` in `lib/l10n/app_{en,tr,es}.arb`) mapped in
  `lib/widgets/settings/app_icon_picker.dart`;
- a disabled `<activity-alias android:name=".LauncherIcon_<id>">` in
  `android/app/src/main/AndroidManifest.xml` (the script warns if one is missing);
- `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (`AppIcon-<id>`) in the three
  Runner configurations of `ios/Runner.xcodeproj/project.pbxproj`.
