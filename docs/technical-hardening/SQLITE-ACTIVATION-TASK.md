# SQLite üretim aktivasyonu ve kararlı sürüm: görev

Kaynak: sahibin 2026-12-18 tarihli "DONDURMA — SQLITE PRODUCTION ACTIVATION & STABLE RELEASE" talimatı. Bu belge bir özettir, talimatın tam metni değildir.

Başlangıç durumu:
- `main` `87147d9` (PR #86)
- Sürüm `1.8.0+23`
- SQLite entegre, varsayılan olarak kapalı
- Dal: `feat/sqlite-activation`

Amaç: Kabul kriterlerini karşılayan native platformlarda SQLite'ı bir sonraki kararlı sürümde varsayılan yapmak. Uzun bir beta ve yeni bir hardening fazı yok.

Ortamlar:
- Fiziksel Xiaomi Android, yerel Linux.
- Windows ve macOS: sahibin onayıyla GitHub runner VM'leri (yerelde sanal makine yok).
- iOS Simulator.
- Erişilebilen tarayıcılar.

Sonuçlar ortama göre ayrı raporlanır.

## Yapılacaklar

- [x] Platform başına aktivasyon yapılandırması. Açık bir `--dart-define` her zaman öncelikli. Web mevcut depolamada kalıyor.
- [x] İleriye uyumlu geri alma build'i: yeni göç başlatmaz, mevcut SQLite'ı açar ve yazar, veri silmez.
- [x] Göç senaryoları:
  - Temiz kurulum.
  - Yayındaki eski sürüm → aday.
  - Journal → aday.
  - Aday → sonraki aday.
  - Aday → geri alma build'i.
- [x] Veri setleri: 100, 1K, 5K, 10K ve (uygun ortamda) 50K. Sayılar ve normalize içerik hash'leri karşılaştırılacak; `integrity_check` çalıştırılacak.
- [x] Kesintili göç: kapatma, öldürme, disk dolu, yazma ve checkpoint hatası, bozuk veritabanı, çoklu süreç/isolate, kaynağın emekliye ayrılması sırasında hata.
- [x] Fonksiyonel kabul (gerçek arayüz), sonuçlar PASS / FAIL / BLOCKED / NOT TESTED / N/A olarak işaretlenecek.
- [x] Android: release kurulum ve güncelleme, D-1 (20 döngü), seçiciyle yedek, bildirim izni, arka plan yenileme, Latest News ve Category widget'ları, yönlendirme.
  - Widget adları birbirinden ayırt edilebilir olacak.
  - Widget başlıkları uygulamanın diline uyacak.
- [x] Windows, Linux, macOS, iOS ve Web platform testleri.
- [x] Journal ve SQLite performans karşılaştırması: aynı ortam, aynı veri.
- [x] CI: analyze, bayrak açık, kapalı ve varsayılan; bütün platform build'leri; CodeQL.
- [x] Platform başına karar: READY / READY WITH LIMITATIONS / BLOCKED.
- [x] Sürüm:
  - Mevcut yayınlarla çakışmayan numara.
  - CHANGELOG ve sürüm notları.
  - Paketler ve SHA-256 değerleri.
  - Secret'ların yalnızca durumu raporlanacak.
- [x] GitHub release workflow'u: her main push'unda değil, yalnızca açık yetkiyle yayın yapacak.
- [x] PR hazırlanacak ve CI'ı geçecek.
- [ ] Tek bir nihai yayın onayı (sahip).

## Onaydan sonra

- Merge commit ile main'e birleştirme ve main CI.
- Onaylanan sürüm numarasıyla tag ve GitHub stable release.
- Mağaza gönderimi, ancak gerekli erişimler ve açık onay varsa.

## Yasaklar

- Migrasyon motorunu yeniden yazmak, gereksiz mimari değişiklik, yeni özellik.
- Doğrulanmadan kaynak arşivi silmek.
- Assertion gevşetmek, test skip etmek.
- Simulator sonucunu fiziksel cihaz sonucu gibi göstermek.
- Başarısız bir platformda SQLite'ı zorla açmak.
- İmza anahtarı değiştirmek.
- Secret sızdırmak.
- Force push.
- Onaysız public release ya da mağaza gönderimi.
