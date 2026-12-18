# Son platform matrisi

Tarih: 2026-12-18, final stabilization sonrası. Ayrıntı ve kanıt:
- [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md) (bu tur)
- [FINAL-CROSS-PLATFORM-ACCEPTANCE.md](FINAL-CROSS-PLATFORM-ACCEPTANCE.md) (önceki tur)

Etiketler: PASS, PASS WITH LIMITATIONS (PWL), FAIL, BLOCKED, NOT TESTED.

Ortam türleri ayrı tutulur:
- **fiziksel**: gerçek cihaz;
- **yerel**: geliştirici makinesi;
- **CI VM**: GitHub runner, fiziksel cihaz değil;
- **Simulator**: iOS Simulator, CI VM üstünde.

## SQLite aktivasyonu (2026-12-18, güncel)

Ayrıntı: [SQLITE-ACTIVATION-REPORT.md](SQLITE-ACTIVATION-REPORT.md).

| platform | ortam | SQLite aktivasyonu | yayın |
|---|---|---|---|
| Android | fiziksel | READY | PASS WITH LIMITATIONS (Play BLOCKED) |
| Linux | yerel | READY | PASS WITH LIMITATIONS |
| Windows | CI VM | READY WITH LIMITATIONS | PASS WITH LIMITATIONS |
| macOS | CI VM (arm64) | READY WITH LIMITATIONS | PASS WITH LIMITATIONS |
| iOS | Simulator | BLOCKED (varsayılan kapalı; fiziksel iPhone kabulüne kadar) | BLOCKED |
| Web | yerel (Firefox, Chromium) | NOT APPLICABLE | PASS WITH LIMITATIONS |

## Hükümler (final stabilization, önceki tur)

| alan | hüküm | ortam | gerekçe |
|---|---|---|---|
| Android | **PWL** | fiziksel | Yükseltme, Journal→SQLite 1K (son kod), çevrimdışı, D-1, D-2, D-4, D-5 ve D-6 izin durumları geçti. D-3 widget ekleme, güncelleme, dokunma, kaldırma ve yeniden ekleme geçti. Sınırlar: tek cihaz; Category widget'ı denenmedi; web etiket düzeltmesi Android'de NOT TESTED; D-4/D-5/D-6 cihaz koşuları `863ef6f`'te |
| Linux | **PWL** | yerel | Son kod release, izole HOME: sürücü 15/15, göç 1K/5K. Sınırlar: XWayland girdisi; arayüz senaryoları önceki turdan |
| Windows | **PWL** | CI VM | Son kod release 15/15, göç 1K/5K, WM_CLOSE. Stale-lock hatası bulundu ve düzeltildi (0/20 → 20/20). Fiziksel Windows yok; arayüz ve seçici denenmedi |
| macOS | **PWL** | CI VM | Son kod release 15/15, göç 1K/5K, izin penceresine otomatik tıklama yok; arayüz açılıyor (D-6'dan önce pencere siyahtı). 106 host testi (önceki tur). Fiziksel Mac yok |
| iOS | **PWL** | Simulator | D-6 düzeltildi: izin cevapsızken açılış, 1K ve 5K göç, yeniden açılış ve arka plan geçti (`863ef6f` ve son kod `e92b530`). Kabul/ret, çevrimdışı okuma ve yedekleme NOT TESTED. Gerçek iPhone yok |
| Web | **PWL** | yerel | Firefox: geri yükleme, kalıcılık, arama; "Could not save" kök nedeninde düzeltildi. Chromium yalnızca yükleme ve çizim (`--password-store=basic`); Safari/Edge denenmedi |
| SQLite migrasyonu | **PWL** | fiziksel + yerel + CI VM + Simulator | Android, Linux, Windows, macOS ve iOS'ta 1K (iOS ve masaüstünde 5K da) kayıpsız ve `integrity_check ok`. Apple'da fiziksel cihaz yok |
| Veri bütünlüğü | **PASS** | hepsi | Her karşılaştırmada içerik alanlarında 0 fark; platformlar arasında aynı anahtar özetleri |
| Performans | **PWL** | fiziksel + yerel + CI VM | Android D-1 c1→c20 −1,3 / −14,0 MB (son build); soğuk açılış 933–1324 ms. CI VM süreleri değişken |
| Merge hazırlığı | **PWL** | — | Kod tarafında engel yok; bayrak kapalı. Apple yalnızca CI VM ve Simulator. Merge sahibin onayını bekliyor ([FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md)) |
| Üretim yayın hazırlığı | **BLOCKED** | — | TH-041: 7 store secret'ı ve üretim imzalı artifact yok. Sürüm, tag ve SQLite etkinleştirmesi sahibin kararı |

## Önceki tur (2026-12-18, stabilization öncesi)

macOS ve iOS **BLOCKED** idi: macOS runner kapasitesi ve Apple persistent WAL test yoklaması; iOS'ta D-6. Merge hazırlığı bu yüzden **BLOCKED** idi. İkisi de bu turda kapandı.

## Ortam

| platform | nerede | derleme | veri |
|---|---|---|---|
| Android | Fiziksel Xiaomi Redmi Note 12 Pro 5G, Android 14 | release, test anahtarı | yalnızca `io.devopen.dondurma.acceptance` |
| Linux | Yerel CachyOS, iç içe KWin (virtual) | release | geçici HOME/XDG |
| Windows | GitHub `windows-latest` VM | release | tek kullanımlık VM |
| macOS | GitHub `macos-latest` VM | release | tek kullanımlık VM, sandbox konteyneri |
| iOS | GitHub macOS VM, Simulator | debug | Simulator konteyneri |
| Web | Yerel Firefox, geçici profil | release | tarayıcı profili |
