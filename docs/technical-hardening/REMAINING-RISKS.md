# Kalan riskler ve öneriler

[Teknik sağlamlaştırma dizini](README.md) · [Bulgular](FINDINGS.md)

Öncelik sırasıyla:

1. **Android release CI doğrulanmadı (TH-002).** AGP 9.3.2 düzeltmesi yalnız yerelde JDK 25 ile derlendi. Branch push edilince `Publish GitHub release` → `apk` işinin JDK 17'de lint'ten geçtiği görülmeli. Geçmezse ikinci adım CI'da JDK 21.
2. **Store yayını BLOCKED (TH-041).** 7 secret eksik; giderme [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md).
3. **Lifecycle gate açılış hatası sessiz (TH-022) ve factory reset kısmi silme (TH-023).** Gate açılamazsa uygulama journal'sız ve gözlem çitsiz çalışır; reset başlatılamazsa ayarlar ekranı yine de yer imlerini/ayarları siler. Öneri: gate durumu UI'de görünür olsun, reset başlatılamazsa hiçbir şey silinmesin; önce bu yolları gerçek mutex/journal hatasıyla sınayan testler.
4. **İkinci masaüstü örneği (TH-024) — düzeltildi, cihazda doğrulanmadı.** Depolama kilidi Linux'ta gerçek süreçlerle sınandı; pencere devri (Linux D-Bus, Windows mutex, macOS) hiç başlatılarak denenmedi, Windows/macOS yalnız CI'da derlenir. Masaüstünde ikinci açılışın mevcut pencereyi öne getirdiği elle doğrulanmalı.
5. **Regex polinom maliyeti (TH-021).** Kural eşleştirmesini zaman bütçeli bir isolate'e taşımak ya da art arda sınırsız niceleyicileri sınırlamak.
6. **Storage mutasyon maliyeti (TH-020).** Gövdeleri ana JSON'dan içerik adresli dosyalara taşıma; reconcile için `mutateMany`; tombstone budama ([STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md)).
7. **Restore tek transaction değil (TH-005 kalanı).** Abonelik/klasör/yer imi adımlarını önce bellekte doğrulayıp tek seferde yazmak; boyut sınırı (TH-031).
8. **Masaüstü test boşlukları (TH-012 kalanı).** 10 atlanan test: 8'inin kurulumu sahte zaman diliminde gerçek Hive G/Ç bekliyor (harness'in `runAsync`'e taşınması tek başına yetmedi, refresh/`pumpAndSettle` beklemesi de incelenmeli); "explorer demotes to a drawer" ve "Focus Read Mode" linux'ta başarısız — gerçek hata mı test mi olduğu masaüstünde çalıştırılarak belirlenmeli.
9. **Sınanmayan eşzamanlılık matrisi hücreleri:** iki gerçek isolate'in aynı Hive kutusuna yazması, devir yarışı, yer imi kaldırma + uçuştaki medya indirmesi, uygulama kapanışında flush, Hive yazımı sırasında süreç öldürme, `_migrateHiveBoxes` (hiç testi yok). Ayrıntı: [appendix/lifecycle-platform-raw.md](appendix/lifecycle-platform-raw.md).
10. **Küçük düzeltmeler (LOW):** URL'leri loglamadan önce userinfo/query temizliği (TH-033); harici açmada yalnız http/https (TH-034); `version ≥ 1` ve ikon değeri doğrulaması (TH-032); önerilen-feed indirmesine sınır/süre (TH-038).
11. **`www.` normalizasyonu (TH-035):** ürün kararı. Birleştirmek güvenli tarafta; ayırmak istenirse yalnız gözlenen yönlendirmelerle ya da açık eşdeğer listesiyle.
12. **Format kapısı (TH-040):** 36 dosya formatsız; ayrı, yalnız-format bir commit ile düzeltilip CI'a eklenebilir.

## Ölçülemeyenler

Uygulama soğuk/sıcak açılış, ilk kullanılabilir UI, ilk görünür makale, UI kare P95/P99, boşta RAM, CPU kullanımı ve gerçek ağda refresh süresi **ölçülmedi**: kullanıcı aynı makinede çalıştığı için uygulama penceresi açılmadı ve cihaz/emülatör oturumu yapılmadı. 10–1.000 feed'lik yerel HTTP refresh benchmark'ı da bu çalışmada yazılmadı. Bu metrikler için tahmin verilmedi.
