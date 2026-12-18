# Merge hazırlığı (main ← feat/indexed-storage)

Tarih: 2026-12-18. Salt okunur inceleme. Merge, sürüm artırma, tag ve yayın yapılmadı; hepsi sahibin onayına bağlı.

## Değişiklik seti

`origin/main` `36636e6` → `feat/indexed-storage` `e92b530` (final stabilization sonrası). Son kod commit'leri:
- `feat/technical-hardening` `6d7af6f`: D-6 `79b891c`, web etiketi `d12b102`, Windows stale-lock `6d7af6f`.
- `feat/indexed-storage` `e92b530`: hardening'in tamamı ve CI değişiklikleri.
- Ayrıntı: [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md).

Hardening dalının her commit'i indexed dalında (`git merge-base --is-ancestor` doğrulandı).

## Kontroller

| kontrol | sonuç |
|---|---|
| Kimlik bilgisi ve imza anahtarı | Yok. Diff'te `.jks`, `.keystore`, `.p12`, `.pem`, `key.properties`, `.env` ya da APK/AAB/IPA yok. Kabul test anahtarı repo dışında |
| Üretim kodunda geçici tanı kodu | Yok. Eklenen satırlarda `print(`, TODO/FIXME/HACK, `debugger(` yok |
| İstenmeyen bağımlılık | Tek yeni bağımlılık `sqlite3: ^3.9.3`. `hooks.user_defines`: iOS ve macOS sistem SQLite'ı, diğerleri paketlenmiş |
| Eski kabul artefaktları | Commit edilmemiş |
| Yanlışlıkla mağaza tetikleyicisi | Yok. `build-and-release.yml` ve `github-apk-release.yml` değişmedi |
| Çözülmemiş merge çakışması | Yok, çakışma işareti bulunmadı |
| Belgelenmemiş migrasyon davranışı | Yok. [STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md) durumları, geri dönüşü ve fabrika ayarlarını anlatıyor |
| Kontrolsüz arka uç geri dönüşü | Yok. Karar diskteki duruma göre veriliyor; bilinmeyen, bozuk ya da yeni şema "kapalı" kalıyor, boş arşiv sayılmıyor. Apple'ın kalıcı WAL'ı (boş `-wal`) sınıflandırıcıda veri sayılmıyor (`lengthSync() > 0`) |
| Bilinen açık P0/P1 | Yok. D-1 ile D-6 arası kapandı; web etiketi ve Windows stale-lock düzeltildi. Açık olanlar P3: arama alanında Türkçe I, D-3 widget'ın cihazda yerleştirilmesi (NOT TESTED) |
| Sürüm | `1.8.0+23`, değişmedi |

Workflow notları:
- `branch-verify.yml` yalnız `feat/technical-hardening` push'unda tetikleniyor, `sqlite-verify.yml` yalnız `feat/indexed-storage` push'unda. Main'e merge sonrası bu tetikleyiciler hiç çalışmaz. Merge öncesinde ya `workflow_dispatch`'e bırakılmalı ya da main/PR tetikleyicisine çevrilmeli (sahibin kararı).
- `desktop-build.yml`'deki `runtime-*` işleri yalnız `runtime_acceptance` girdili manuel tetiklemede çalışıyor.

## Önerilen merge stratejisi

1. **Aynı PR'da iki dal yok.** `feat/indexed-storage` hardening'in tamamını içeriyor. Tek PR: `feat/indexed-storage` → `main`, **merge commit ile** (squash değil). 149 commit'in kanıt ve rapor bağlantıları commit SHA'larına dayanıyor; squash bunları koparır.
2. **SQLite bayrağı kapalı kalır.** `DONDURMA_INDEXED_STORAGE` varsayılanı `false`. Merge, üretimde göçü başlatmaz.
   - Diskte veritabanı olmayan her kurulum Journal'da kalır.
   - Bayrak kapalı derleme, etkin bir veritabanını yine de açar (ileriye uyumlu geri dönüş için).
3. **Merge'den önce:**
   - Dal koruması ve PR CI'ı (`build-and-release.yml` PR işleri, `Desktop builds`) yeşil olmalı.
   - `branch-verify` ve `sqlite-verify` tetikleyicileri için karar verilmeli.
   - macOS ve iOS çalışma zamanı sonucu platform tablosunda okunmalı (CI VM ve Simulator; fiziksel Apple cihazı yok).
4. **Merge'den sonra ayrı bir karar:** SQLite'ı üretimde açmak.
   - Önerilen sıra: Android ve masaüstü (Linux, Windows) önce, kademeli.
   - Apple platformları, macOS ve iOS'ta gerçek bir cihazda release çalışma zamanı kabulü geçene kadar beklemeli. D-6 düzeltildi.

## SQLite üretim etkinleştirme politikası (gözden geçirme)

- Yetkili arka uç diskteki durumdur, bayrak değil. Bayrak yalnız göçe izin verir.
- Göç kaynağı doğrulanınca etkinleşir. Kaynak journal, yeniden adlandırmanın dizin senkronizasyonuyla kalıcı hale gelmesinden sonra kaldırılır.
- **İleriye uyumlu geri dönüş:** SQLite etkinleştirildikten sonra geri alma ancak veritabanını açabilen, göçü kapalı, aynı ya da daha yüksek `versionCode`'lu bir derlemeyle yapılır.
  - Yalnız Journal bilen eski bir ikili geri alma aracı değildir: arşivi boş görür.
  - Mağazalar daha düşük `versionCode`'a dönüşe zaten izin vermez.
- Etkinleştirmeden önce sürüm notunda "geri dönüş kayıpsız değildir" uyarısı yer almalı.

## Kalan üretim yayın gereksinimleri

[RELEASE-CHECKLIST.md](RELEASE-CHECKLIST.md). Özet: TH-041.
- **Mevcut secret'lar (adları):** `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
- **Eksik 7 secret:** `PLAY_SERVICE_ACCOUNT_JSON`, `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROFILE_BASE64`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64`, `ASC_KEY_ID`.
- Üretim imzalı artifact yok.
- Secret değerlerine erişilmedi.

## Hükümler

- **Merge hazırlığı: PASS WITH LIMITATIONS** (final stabilization sonrası). Kod tarafında engel yok; SQLite bayrağı kapalı, mevcut kullanıcılar otomatik taşınmaz. Apple yalnızca CI VM ve Simulator'da doğrulandı. Merge sahibin son onayını bekliyor.
- Önceki hüküm (stabilization öncesi): BLOCKED. Apple çalışma zamanı kabulü yapılamamıştı.
- **Üretim yayın hazırlığı: BLOCKED.** TH-041 eksik.

Tüm platformlar: [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md).
