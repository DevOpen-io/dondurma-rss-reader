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
- [ ] D-2 düzeltmesi + testler (`feat/technical-hardening`).
- [ ] Sahibi ölünce kapanan worker (ortak yardımcı) + anahtar kelime regex worker'ı + testler (`feat/technical-hardening`).
- [ ] Hardening dalı → indexed dalına merge; SQLite worker'ına aynı sahiplik + testler.
- [ ] Host kalite kapıları (analyze, tam test, bayrak açık/kapalı, kritik testler ×20, kill loop'lar).
- [ ] Düzeltilmiş release kabul APK'ları (test anahtarı), kimlik kaydı.
- [ ] Cihaz: D-1 bellek kabulü (1K/5K ≥20 döngü, 3 oturum, kontroller, 30 dk karma).
- [ ] Cihaz: D-2 gerçek seçici round-trip (1K ×5, 5K ×3, ek durumlar).
- [ ] Cihaz: daha önce test edilmeyen işlevler (çoklu feed, kategori, sıralama/filtre, anahtar kelime/regex, yalnız göster, arka plan yenileme).
- [ ] Cihaz: hedefli migrasyon yeniden kabulü (1K, 5K, 5 kesinti).
- [ ] Cihaz: performans karşılaştırması.
- [ ] CI (varsayılan, masaüstü, SQLite açık).
- [ ] Raporlar ve REMAINING-RISKS güncellemesi; dalların push edilmesi.
