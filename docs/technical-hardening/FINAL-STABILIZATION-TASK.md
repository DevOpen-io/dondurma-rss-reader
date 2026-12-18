# Final release stabilization — görev

Kaynak: sahibin 2026-12-18 tarihli "FINAL RELEASE STABILIZATION" talimatı. Aşağıdaki metin özettir; talimatın tam metni değildir.

Amaç yeni özellik geliştirmek değil. Dondurma'yı main'e güvenle birleştirilebilir hale getirmek.

Başlangıç: `feat/technical-hardening` `8995e16`, `feat/indexed-storage` `5d3e7a1`, `main` `36636e6`.

## Yapılacaklar

- [x] **D-6 (iOS ilk açılış):** düzeltildi (`79b891c`). Simulator'da kabul/ret, çevrimdışı okuma ve yedekleme NOT TESTED; ayrıntı [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md).
  - Kök nedeni kesin doğrula; hipotezi doğrudan kabul etme.
  - Önce başarısız regresyon testi, sonra düzeltme.
  - İzin verildiğinde, reddedildiğinde ve henüz cevaplanmadığında uygulama kullanılabilir olmalı.
  - Yinelenen izin isteği olmamalı. Mevcut tercihler korunmalı. Android ve masaüstünde gerileme olmamalı.
  - Simulator senaryoları: temiz kurulum, kabul, ret, cevapsız, yeniden açılış, 1K/5K taşıma, bütünlük, çevrimdışı okuma, yedekleme/geri yükleme, kapat-aç.
  - İzin penceresi CI'da otomatik kabul edilerek hata gizlenmemeli.
- [x] **Web "Could not save":** düzeltildi (`d12b102`). Chromium sorunu ortamdan kaynaklanıyordu.
  - Veri kaybı mı, durum yönetimi mi, belirle. Kaynağını düzelt.
  - Firefox regresyonu.
  - Chromium neden çalışmadı, araştır.
- [x] **Journal testleri:** düzeltildi. Ayrıca bulunan Windows stale-lock hatası da düzeltildi (`6d7af6f`). `journal_fold_test.dart`, `journal_maintenance_test.dart`, `journal_visibility_test.dart`.
  - Altyapı mı, zamanlama mı, kilit mi, gerçek eşzamanlılık hatası mı, belirle.
  - Sabit bekleme yerine olay senkronizasyonu kullan. Assertion gevşetme, skip yok, kör timeout yok.
  - Her dosyayı en az 20 kez çalıştır.
- [x] **Android (`io.devopen.dondurma.acceptance` paketi):** D-3 widget hariç tamamlandı. Widget sahibin elle yerleştirmesini bekliyor. D-1, D-2, D-3 widget (yerleştir/güncelle/kaldır), D-4, D-5, D-6 etkisi, Journal → SQLite.
- [x] **Son doğrulama (iki dal):** tamamlandı. Kapasite yüzünden iptal olan iOS işleri bir kez yeniden denendi ve geçti.
  - Tam suite ve analyze.
  - indexed dalında SQLite bayrağı açık ve kapalı.
  - Android release; Windows, Linux, macOS, iOS ve Web.
  - Kritik testleri tekrar tekrar çalıştır.
  - hardening ⊂ indexed olduğunu doğrula.
  - CI bekleyicilerinin süre sınırı olsun.
- [x] **Belgeler:**
  - Platform matrisi, kalan riskler, Phase 5 ve kabul raporları, destek sınırları, aktivasyon ve rollback politikası tutarlı olsun.
  - Fiziksel cihaz sonuçları, CI runner ve Simulator sonuçlarından ayrı tutulsun.
- [x] **Merge hazırlığı:** strateji korundu; merge sahibin onayını bekliyor.
  - Tek PR: indexed → main.
  - SQLite varsayılan olarak KAPALI. Otomatik taşıma yok.
  - Yedek ve biçim uyumluluğu korunsun.

## Yasaklar

- Yeni özellik, gereksiz refactor, güvenlik kontrolü kaldırma.
- CI hatası gizleme; kanıtsız "flaky" demek.
- Test edilmeyeni başarılı göstermek.
- Anahtar ve secret'lara dokunmak.
- Force push, main'e merge, sürüm artırma, tag, release, mağaza gönderimi.
- Main merge'ü sahibin son onayını bekler.

## Final rapor (Türkçe)

1. Düzeltilen hatalar ve kesin kök nedenler.
2. Öncesi ve sonrası test sonuçları.
3. Platform kabul tablosu.
4. Flaky testlerin tekrarlı çalışma sonuçları.
5. CI sonuçları ve commit hash'leri.
6. Veri bütünlüğü ve performans.
7. Kalan riskler.
8. Merge stratejisi.
9. Üretim yayını için kalan gereksinimler.

Ayrı kararlar: MERGE, ANDROID RELEASE, IOS RELEASE, DESKTOP RELEASE ve SQLITE ACTIVATION READINESS.
