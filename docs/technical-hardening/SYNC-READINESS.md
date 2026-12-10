# Yedekleme ve senkronizasyon hazırlığı

[Teknik sağlamlaştırma dizini](README.md) · [Ham denetim](appendix/storage-backup-sync-raw.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

## Mevcut yedek (JSON, `format: dondurma-backup`, `version: 1`)

Kapsam: ayarlar (kayıtlı aramalar dahil), abonelikler, klasörler/ikonlar/sıra, yer imleri (`FeedItem` + `tags`), `(feedUrl, id)` okundu işaretleri. Kapsam dışı: çıkarılmış tam metin, görseller, kalıcı kayıt gövdeleri.

Doğrulanan davranışlar (mevcut testler + bu çalışma):

| Senaryo | Durum |
|---|---|
| Export → import tur | ✓ mevcut test |
| Bozuk JSON / yanlış tip / yanlış format | ✓ `notABackup` |
| Daha yeni sürüm | ✓ `tooNew` |
| `version` ≤ 0 | ✗ kabul ediliyor (TH-032, LOW, DEFERRED) |
| Yinelenen abonelik | ✓ normalize URL ile tekilleştiriliyor |
| Aynı ID'li iki feed'in yer imi | ✓ **düzeltildi** (TH-003) |
| Etiketler, kayıtlı aramalar | ✓ mevcut testler |
| Yer imi yazımı başarısız | ✓ **düzeltildi**: restore hata verir (TH-004) |
| Kısmi restore sonrası ayarlar | ✓ **düzeltildi**: ayarlar en son (TH-005); restore hâlâ tek transaction değil |
| Çok büyük dosya | ✗ boyut sınırı yok (TH-031) |
| Okundu işareti sınırı (10.000) | sınırın üstü budanıyor (TH-030, tasarım gereği) |
| Disk dolu / süreç öldürme ortasında restore | test edilmedi (gerçek disk dolu ortamı yok) |

## Tam çevrimdışı yedek (fizibilite, uygulanmadı)

Hafif JSON yedek korunmalı; tam yedek ayrı, isteğe bağlı bir arşiv olmalı:

- **Biçim:** ZIP (`package:archive` zaten geçişli bağımlılık) içinde `manifest.json` + mevcut `backup.json` + `records/` (kayıt başına JSON) + `media/m_<16 hex>` dosyaları.
- **Manifest:** `format: dondurma-archive`, `version`, uygulama sürümü, oluşturma zamanı, her girdi için `{path, size, sha256}`.
- **İçe aktarma güvenliği:** yalnız `^records/[^/]+\.json$` ve `^media/m_[0-9a-f]{16}$` yolları (path traversal yok); toplam açılmış boyut ve girdi sayısı üst sınırı (zip bomb); her dosyada boyut + sha256 doğrulaması; önce geçici dizine açma, sonra mevcut `ArticleMediaStore` publish protokolüyle (lifecycle ticket altında) taşıma; manifest geçersizse hiçbir şey yazılmaz.
- **Kimlik:** kayıtlar `ArticleRef` (feed URL + normalize ID) ile birleşir; mevcut kayıt varsa sahiplik birleşir, gövde yalnız `bodyState != ready` ise yazılır.
- **Akış:** medya dosyaları akışla okunur/yazılır; tüm arşiv belleğe alınmaz.

Bu yeni bir üretim formatı olduğu için bu sprintte uygulanmadı.

## Senkronizasyon hazırlığı

| Gereksinim | Durum |
|---|---|
| Kararlı kimlik | ✓ abonelik: normalize URL; yer imi/okundu: `(feedUrl, guid ?? link ?? gen:)` |
| Değişiklik zaman damgası | ✗ hiçbir varlıkta yok |
| Silme yayılımı | ✗ abonelikten çıkma, yer imini kaldırma, okunmadı yapma iz bırakmıyor; okundu kümesi sınırlı ve budanıyor ("işaret yok" ≠ "okunmadı") |
| Cihaz kimliği | ✗ yok |
| Idempotent işlemler | kısmen (restore birleştirir; silme taşımaz) |
| Artımlı değişiklik takibi | ✗ |

Önerilen sıra:

1. Kurulum kimliği (rastgele, yerel, yedekte taşınır) + varlık başına `updatedAt` + silme kayıtları (tombstone) — yerel değişiklik, ağ yok.
2. Silmeleri birleştirebilen `version: 2` yedek formatı (v1 okumaya devam).
3. İlk taşıma: kullanıcı kontrollü **WebDAV** (Nextcloud vb.).

| Yöntem | Artı | Eksi |
|---|---|---|
| WebDAV | Kullanıcının sunucusu, hesap yok, basit dosya senkronu | Çakışma çözümü istemcide; kimlik bilgisi saklama gerekir |
| Kendi barındırılan özel sunucu | Tam kontrol | Bakım yükü; proje için merkezi backend riski |
| FreshRSS / Google Reader API | Mevcut ekosistem, okundu/yıldız senkronu | Uzak hesap modu demek; yerel-öncelikli modelden ayrı bir mod olarak tasarlanmalı |
| Google Drive | Yaygın | Google hesabı + OAuth; gizlilik vaadiyle gerilim |
| iCloud | Apple'da şeffaf | Yalnız Apple; Android/Linux/Windows yok |
| P2P (yerel ağ) | Sunucu yok | Keşif, NAT, iki cihazın aynı anda açık olması; karmaşık |

Zorunlu hesap, merkezi backend ya da üçüncü taraf bulut bağımlılığı eklenmedi.
