# Yayın kontrol listesi (taslak)

Sahibin onayı olmadan hiçbir adım uygulanmaz. Yayın akışı: [docs/operations/releases.md](../operations/releases.md).

## Merge öncesi

- [ ] [FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md) ve [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md) sahibe okundu ve onaylandı.
- [ ] macOS ve iOS çalışma zamanı sonucu (CI VM ve Simulator, [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md)) kabul edildi ya da açık risk olarak yazıldı.
- [ ] Tek PR: `feat/indexed-storage` → `main`, merge commit. PR CI yeşil.
- [x] D-6 (iOS ilk açılışta bildirim izni bekleme) düzeltildi (`79b891c`); Simulator'da izin cevapsızken göç geçti.
- [x] D-3 Latest News widget'ı fiziksel cihazda eklendi, güncellendi, dokunuldu, kaldırıldı ve yeniden eklendi.
- [ ] Category widget'ı denendi (denenmedi).
- [x] `branch-verify` ve `sqlite-verify` main push'unda ve main'e açılan PR'larda da çalışıyor.

## Yayın öncesi (TH-041)

- [ ] 7 store secret'ı GitHub'a eklendi (değerler repo dışında):
  - [ ] `PLAY_SERVICE_ACCOUNT_JSON`
  - [ ] `APPLE_CERTIFICATE_BASE64`
  - [ ] `APPLE_CERTIFICATE_PASSWORD`
  - [ ] `APPLE_PROFILE_BASE64`
  - [ ] `ASC_ISSUER_ID`
  - [ ] `ASC_KEY_BASE64`
  - [ ] `ASC_KEY_ID`
- [ ] Android imza secret'ları (mevcut) üretim anahtarına işaret ediyor. Kabul test anahtarı (`626a71ff…`) asla kullanılmıyor.
- [ ] "Validate without submitting" adımı ([releases.md](../operations/releases.md)) yeşil.
- [ ] `version:` artışı (`1.8.0+23` → yeni) yalnız sahibin onayıyla, ayrı bir commit'te.
- [ ] Sürüm notları ([RELEASE-NOTES-DRAFT.md](RELEASE-NOTES-DRAFT.md)) üç dilde (en/tr/es) Play ve App Store metinlerine işlendi.

## SQLite'ı üretimde açmadan önce (ayrı karar)

- [ ] Bayrağı açan derleme önce iç test kanalında (Play internal, TestFlight).
- [ ] Apple: macOS ve iOS'ta gerçek cihazda release çalışma zamanı kabulü (migrasyon 1K/5K, yedekten geri yükleme, yeniden başlatma, izin kabul/ret). CI VM ve Simulator kanıtı var; fiziksel cihaz yok.
- [ ] Geri dönüş planı: bir sonraki yayın da veritabanını açabilmeli. Daha eski bir Journal ikilisine dönüş yok ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md)).
- [ ] Sürüm notunda veri taşıma ve geri dönüş uyarısı.

## Yayın günü

- [ ] Tag yalnız `vMAJOR.MINOR.PATCH` ve yalnız sahip tarafından atılır.
- [ ] Mağaza gönderimleri sırayla ilerler. Aktif bir yayın varken yeni tag atılmaz.
- [ ] Yayın sonrası: Android vitals, çökme ve ANR, ilk 48 saatte geri bildirim.
