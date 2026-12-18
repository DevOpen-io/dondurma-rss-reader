# Fiziksel cihaz kabulü — hata düzeltme sprinti (D-1, D-2)

Sahibin yetkisiyle dar kapsamlı düzeltme sprinti. Mimari değişmez (doğrudan SQLite). Main merge, tag, sürüm artırma, release ve mağaza gönderimi yok; üretim imzasına dokunulmaz.

Başlangıç: `feat/technical-hardening` `fbd0ab6` (Journal işlevsel `f1e3e60`), `feat/indexed-storage` `2cd5312` (SQLite işlevsel `7385fe4`, build ağacı `78c6cb5`). Önceki kabul APK'ları, raporlar ve kanıtlar `~/dondurma-acceptance/` altında salt okunur tutulur. Yeni kanıtlar `~/dondurma-acceptance/physical-device-results/defect-resolution/`, yeni APK'lar `~/dondurma-acceptance/defect-resolution/` altına gider.

## Hatalar

- **D-1 (P1, SQLite):** Activity her yeniden oluşturulduğunda (BACK → başlatıcı → yeniden açma, aynı süreç, `WARM`) PSS ~110–135 MB artıyor ve geri dönmüyor.
- **D-2 (P1, iki aday):** "Save to device" ile Downloads'a kaydedilen yedek, Restore backup akışında "This file is not a Dondurma backup." hatası veriyor.
- **D-3 (P3):** kabul paketi son eki yüzünden widget alıcısı bulunamıyor (yalnız test kimliği).

## Kontrol listesi

- [x] Orijinal APK'lar, `SHA256SUMS` ve raporlar salt okunur yapıldı; SHA doğrulandı.
- [x] D-1 yeniden üretildi (profil tanı derlemesi + VM service): her yeniden oluşturmada yalnız `indexed-archive` içeren yetim bir isolate grubu kalıyor.
- [x] D-2 yeniden üretildi: `file_selector_android` `OpenableColumns.SIZE=0` ile 0 bayt okuyor; eklentinin kendi kopyası tam boyutta.
- [x] D-2 düzeltmesi + testler (`feat/technical-hardening`).
- [x] Sahibi ölünce kapanan worker (ortak yardımcı) + anahtar kelime regex worker'ı + testler (`feat/technical-hardening`).
- [x] Hardening dalı → indexed dalına merge; SQLite worker'ına aynı sahiplik + testler.
- [x] Host kalite kapıları (analyze, tam test, bayrak açık/kapalı, kritik testler ×20, kill loop'lar).
- [x] Düzeltilmiş release kabul APK'ları (test anahtarı), kimlik kaydı.
- [x] Cihaz: D-1 bellek kabulü (1K/5K ≥20 döngü, 3 oturum, kontroller, 30 dk karma).
- [x] Cihaz: D-2 gerçek seçici round-trip (1K ×5, 5K ×3, ek durumlar).
- [x] Cihaz: daha önce test edilmeyen işlevler (çoklu feed, kategori, sıralama/filtre, anahtar kelime/regex, yalnız göster, arka plan yenileme).
- [x] Cihaz: hedefli migrasyon yeniden kabulü (1K, 5K, 5 kesinti).
- [x] Cihaz: performans karşılaştırması.
- [x] CI (varsayılan, masaüstü, SQLite açık).
- [x] Raporlar ve REMAINING-RISKS güncellemesi; dalların push edilmesi.

## Sonuç (2026-12-17)

Fix commit'leri: `46b1729` (D-2), `9bb7a04` (sahibine bağlı worker'lar), `2805560` (merge), `485a2f9` (SQLite worker'ı, D-1). Kabul APK'ları bu commit'lerden; sonraki commit'ler yalnız doküman.

- **D-1: PASS.** Kök neden: `Isolate.spawn` ile açılan SQLite worker'ı motoru yok edilen kök isolate'ten uzun yaşıyor, isolate grubunu ve ölü motorun heap'ini tutuyordu. Düzeltme: worker sahibini izler, sahibi ölünce açık işlemi geri alır, bağlantıyı ve portları kapatır. Cihazda (release) 6 oturum × 20 BACK → yeniden açma: yeniden oluşturma başına medyan büyüme 0.2–1.4 MB (önce 105–195 MB); VM service tek isolate grubu gösteriyor.
- **D-2: PASS.** Kök neden: `file_selector_android` sağlayıcının bildirdiği `SIZE=0` kadar okuyordu. Düzeltme: Android'de seçilen belge EOF'a kadar, sınırlı (yedek 128 MiB, OPML 16 MiB) okunur. Gerçek sistem seçicisiyle 16/16 round-trip, 20 dışa aktarımın içeriği birebir aynı.
- **D-3:** düzeltilmedi; yalnız kabul kimliğini etkileyen bilinen sınırlama (bkz. REMAINING-RISKS).
- **Yeni bulgu D-4 (P3, önceden var):** anahtar kelime kurallarında Türkçe noktalı/noktasız I büyük-küçük harf eşleşmiyor (`İstanbul` kuralı `İSTANBUL` başlığını gizlemiyor). Bu sprintte düzeltilmedi.
- **Yeni bulgu D-5 (P3, UX, önceden var):** arama açıkken BACK uygulamadan çıkıyor.

Ayrıntılı raporlar ve kanıtlar repo dışında: `~/dondurma-acceptance/physical-device-results/defect-resolution/reports/`.
