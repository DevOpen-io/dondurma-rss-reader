# Güvenlik denetimi

[Teknik sağlamlaştırma dizini](README.md) · [Ham denetim](appendix/security-audit-raw.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

Kapsam: güvenilmeyen RSS/HTML içeriği, URL şemaları, yönlendirmeler, yanıt boyutları, regex DoS, XML, OPML ve yedek içe aktarma, medya dosya adları, loglar, WebView köprüleri, native FFI kilidi, vendored `flutter_tts`, Android bileşenleri. Yerel ağ/localhost/self-hosted feed erişimi kısıtlanmadı.

## Bulgular

| ID | Bulgu | Severity | Doğrulama | Durum |
|---|---|---|---|---|
| TH-006 | Regex kural ReDoS (üstel) | MEDIUM | yeniden üretildi (24 karakter → 4,9 s) | FIXED `1817ad8` |
| TH-021 | Regex kural polinom maliyeti (`a*a*x` 1000 karakter → 1,4 s) | MEDIUM | yeniden üretildi | DEFERRED |
| TH-007 | Google News yönlendirme cevabı sınırsız okunuyor | MEDIUM (otomatik tam metin açıkken) | yeniden üretildi (64 MiB) | FIXED `a60565c` |
| TH-008 | Paylaşılan link temizliği karesel (export edilmiş activity) | LOW | yeniden üretildi (6,7 s) | FIXED `7976144` |
| TH-033 | Feed URL'leri (kimlik bilgisi/token içerebilir) release'te loglanıyor | LOW | okundu | DEFERRED |
| TH-034 | Uygulama içi tarayıcı "harici aç": şema kontrolü yok | LOW | PLAUSIBLE | DEFERRED |
| TH-038 | OPML şema kontrolü yok; önerilen-feed indirmesi sınırsız; `allowBackup` varsayılan; Hive şifresiz | INFORMATIONAL | okundu | DEFERRED |
| TH-031 | Yedek/OPML dosya boyutu sınırsız | LOW | okundu | DEFERRED |

TH-007 düzeltmesinde host kısıtlaması (`news.google.com`) bilerek eklenmedi: mevcut testler yönlendirme akışını loopback sunucuda sınıyor ve asıl risk (sınırsız okuma) sınırla tamamen kapanıyor.

## Güvenli bulunanlar (kanıt ham denetimde)

- Feed linkleri `openArticleLink` üzerinden https'e zorlanıyor; `flutter_html` iframe/script çalıştırmıyor; ham `file://` görseller engelli.
- Medya dosya adları sabit `m_` + 16 hex; path traversal yok.
- Feed: manuel yönlendirme (yalnız http/https), 8 MiB sınır, 20 s süre; medya ve sayfalar `sendBounded`.
- XML: varlık genişletme ve harici varlık yok (`xml` ve `dart_rss` ile denendi).
- Yedek içe aktarma: tip ve izinli değer kontrolü, geri yüklemeden önce onay.
- WebView: uygulamada ve `adblocker_webview 2.3.0`'da JS köprüsü yok; enjekte betiklerde sayfa verisi yok.
- Native FFI mutex: NUL kontrolü, `O_NOFOLLOW`, close öncesi finalizer ayrılıyor.
- Vendored `flutter_tts`: paketleme dışında upstream 4.2.5 ile aynı.
- Android widget PendingIntent'leri hedefi açıkça adlandırıyor; paylaşılan link yalnız "Feed ekle" diyalogunu açıyor.

## Bağımlılıklar

Toplu güncelleme yapılmadı. Tek bağımlılık değişikliği build aracı: AGP 9.3.1 → 9.3.2 (TH-002). Çalışma ağacında beliren toplu `pubspec.lock` yükseltmesi bu çalışmaya dahil edilmedi.
