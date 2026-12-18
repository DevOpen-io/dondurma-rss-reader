# Changelog

User-facing notes per release; store texts live in `fastlane/metadata/android/*/changelogs/<build>.txt`.

## 1.9.0 (build 24)

1.8.0 (build 23) was tagged but never published; its changes ship here.

- **Offline archive on SQLite.** On Android, macOS, Linux and Windows the saved-article archive moves from the journal file into a SQLite database on first launch. The move is automatic, checked before the old archive is removed, and resumes if it is interrupted. iPhone and the web keep their current storage in this release.
- **Backups.** Backups saved with "Save to device" restore correctly. A backup made by an earlier version restores into this one.
- **Filters and search.** Turkish keyword rules match dotted and dotless I (İ/ı/I/i). On Android, Back closes an open search before it leaves the app.
- **First launch on iPhone and Mac.** The app no longer waits for the notification permission prompt to be answered.
- **Restored bookmarks.** They no longer show a false "Could not save" while their saved copies are written.
- **Windows.** A file-lock race that could block saving for up to two minutes is fixed.
- **Home screen widgets.** The two widgets have distinct names, and their titles follow the app language.
- **Look.** New app icon with the ice cream mascot (styles in Settings), new launch screen, "RSS" spelled correctly everywhere.

## 1.7.0 (build 22)

Published on GitHub on 2026-11-16.
