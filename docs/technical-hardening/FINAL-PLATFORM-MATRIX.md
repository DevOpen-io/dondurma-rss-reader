# Son platform matrisi

Tarih: 2026-12-18. Ayrıntı ve kanıt: [FINAL-CROSS-PLATFORM-ACCEPTANCE.md](FINAL-CROSS-PLATFORM-ACCEPTANCE.md).

Etiketler: PASS, PASS WITH LIMITATIONS (PWL), FAIL, BLOCKED, NOT TESTED.

## Hükümler

| alan | hüküm | gerekçe |
|---|---|---|
| Android | **PWL** | Fiziksel cihazda D-1, D-2, D-4, D-5, migrasyon, çevrimdışı ve arka plan yenilemesi geçti. Sınırlar: tek cihaz; D-3 widget davranışı denenmedi; kesinti testleri force-stop ile |
| Linux | **PWL** | Release, izole veri, gerçek arayüz ve migrasyon 1K/5K. Sınırlar: girdi XWayland ile; bazı kısayollar, sıralama, gerçek ağ kesintisi ve Unicode veri yolu denenmedi |
| Windows | **PWL** | GitHub runner VM'inde release ikilileri: migrasyon 1K/5K, tek örnek, WM_CLOSE, handle bırakma, Unicode ikili yolu. Arayüz senaryoları, seçici ve Unicode veri yolu denenmedi |
| macOS | **BLOCKED** | Runner kapasitesi; tek koşu test yoklaması (Apple persistent WAL) yüzünden çalışma zamanına ulaşmadı. Yalnız derleme ve host testi kanıtı var |
| iOS | **BLOCKED** | Yalnız simülatör (debug). İlk açılış bildirim izni sorusunda bekliyor (D-6, gözlem). Migrasyon doğrulanamadı |
| Web | **PWL** | Firefox'ta release: açılış, geri yükleme, yer imleri, yenileme sonrası kalıcılık, arama, konsol temiz. SQLite kodu pakette yok. Chromium, CORS altında feed okuma ve dışa aktarım denenmedi |
| SQLite migrasyonu | **PWL** | Android (cihaz), Linux ve Windows'ta release ile 1K/5K kayıpsız. Apple'da çalışma zamanında doğrulanmadı |
| Veri bütünlüğü | **PASS** | Her karşılaştırmada içerik alanlarında 0 fark, `integrity_check ok`, platformlar arasında aynı anahtar özetleri |
| Performans | **PWL** | D-1 sabit (cihaz +0,36 MB/döngü). D-4: EN +%1,3, ES +%0,9, TR-eşleşmeyen +%32,5 (JIT). Bu sprintte Android soğuk başlangıç ve kaydırma yeniden ölçülmedi |
| Merge hazırlığı | **BLOCKED** | Kod tarafında engel yok. Ama macOS ve iOS çalışma zamanı kabulü yapılamadı; görev kuralı gereği diğer platformlar geçti diye hazır denmiyor. Sahip Apple riskini kabul ederse merge stratejisi hazır ([FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md)) |
| Üretim yayın hazırlığı | **BLOCKED** | TH-041: 7 store secret'ı ve üretim imzalı artifact yok. Sürüm, tag ve SQLite etkinleştirmesi sahibin kararı |

## Ortam

| platform | nerede | derleme | veri |
|---|---|---|---|
| Android | Fiziksel Xiaomi Redmi Note 12 Pro 5G, Android 14 | release, test anahtarı | yalnız `io.devopen.dondurma.acceptance` |
| Linux | Yerel CachyOS, iç içe KWin (virtual) | release | geçici HOME/XDG |
| Windows | GitHub `windows-latest` VM | release | tek kullanımlık VM |
| macOS | GitHub `macos-latest` VM | release | (çalıştırılamadı) |
| iOS | GitHub macOS VM, simülatör | debug | simülatör konteyneri |
| Web | Yerel Firefox, geçici profil | release | tarayıcı profili |
