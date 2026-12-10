# Uygulanan değişiklikler

[Teknik sağlamlaştırma dizini](README.md) · [Bulgular](FINDINGS.md)

> **Phase 2 durum notu:** Bu belge Phase 1 adayını (`936862c`) anlatır. Güncel durum, test sayıları ve karar için [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) geçerlidir; çelişen yerlerde o rapor esas alınır.

Branch: `feat/technical-hardening` (yerel, push edilmedi), taban `36636e6`. Her değişiklik ayrı commit; her birinden sonra tam test paketi koşuldu.

| Commit | Bulgu | Değişiklik | Neden bu çözüm / alternatifler | Doğrulama | Kullanıcı etkisi | Geri alma |
|---|---|---|---|---|---|---|
| `f26d86e` | TH-001 | `FullTextExtractionService.extract()` → çağrıya ait `FullTextResult` (`extracted`/`deferred`/`failed`, HTTP status); `extractFullText()` sarmalayıcı; URL-global `_deferredUrls` kaldırıldı; hazırlık hattı kendi sonucunu okur. | Roadmap'in önerdiği "sonuç tipi" yönü; çağrı-başına token alternatifi daha karmaşık. Deferred anlamı birebir korundu (istek atılmadan atlanan çağrı + host cooldown şartı). | Önce kırmızı repro (`extraction_race_test.dart`), 2/10 eşzamanlı çağrı testleri, mevcut s3 deferred testi aynı assertion'larla yeni seam'e taşındı. | Gerçek 429 artık deneme sayılıyor ve retry planlanıyor. | `git revert f26d86e` |
| `511f9a6` | TH-035 | `hostKey` karakterizasyon testleri. | Davranış değişikliği kanıtsız ve risk artırıcı; önce sabitlendi. | 7 test. | Yok. | revert |
| `20d7a7b` | TH-011 | `FeedFetchMetadata` (validators/redirects) ön ve arka planda ortak. | En küçük, kendi içinde tutarlı ayrıştırma; format aynı. | Yeni testler + tam paket. | Yok. | revert |
| `2a0469d` | TH-002 | AGP 9.3.1 → 9.3.2. | En küçük ve kaynağında düzeltme; lint açık kalır. JDK 21'e geçiş alternatif. | Yerel release APK/AAB + debug derlemesi; CI doğrulaması push sonrası. | Release APK CI'da üretilebilir olmalı. | revert |
| `e2e86f9` | — | `tool/benchmarks/` host benchmark'ları. | Tekrarlanabilir önce/sonra ölçümü. | Baseline worktree'de ve HEAD'de koşuldu. | Yok. | revert |
| `7c3e28a` | TH-003/004/005 | Restore: kaynak başına yer imi kimliği; yer imi yazımı beklenir; ayarlar en son. `restoreBookmarks` → `Future<int>`. | Dokümana uyum; tam transaction ayrı iş. Reset çiti için `generation` await öncesi yakalanır. | 2 kırmızı-yeşil test. | Aynı GUID'li iki feed'in yer imleri kaybolmaz; başarısız restore ayarları değiştirmez. | revert |
| `a60565c` | TH-007 | Google News batchexecute cevabı `sendBounded` ile 256 KiB. | Host kısıtlaması mevcut testleri bozar ve gereksiz; sınır riski kapatır. | Kırmızı-yeşil test (64 MiB → sınırda durur). | Yok. | revert |
| `1817ad8` | TH-006 | Regex guard: tekrarlanan grubun içinde niceleyici ya da `\|` varsa red (kaçışlar ve karakter sınıfları atlanır). | Sözdizimsel guard üstel sınıfı kapatır; polinom sınıf için isolate + zaman bütçesi gerekir (ertelendi). | 7 red + 6 kabul durumu testi. | `(foo\|bar)+` gibi nadir desenler artık reddedilir (kural atlanır). | revert |
| `7976144` | TH-008 | `sharedUrl` doğrusal. | Sonuç birebir aynı. | Kırmızı-yeşil test. | Yok. | revert |
| `b4627ed` | TH-009 | `ArticleRecordStore.mutateMany`; cleanup sweep iki adımı tek kilitli partide. | Kilit içi yeniden doğrulama korunur, parti hep-ya-hiç (önceki kısmi uygulamadan daha güvenli). | 3 store testi; s5 yarış testi kancası yeni yola genişletildi (assertion'lar aynı). 1.000 kayıtta 3.481 → 38,4 ms (benchmarks/comparison.csv). | Cache kaydı sonrası arka plan işi çok daha kısa. | revert |
| `2aea22b` | TH-010 | Refresh: lifecycle ticket loading durumundan önce alınır. | En küçük sıralama değişikliği. | Kırmızı-yeşil test. | Reset sırasında/sonrasında takılı kalan yükleniyor göstergesi yok. | revert |
| `1561e1b` | TH-005 | `restoreBookmarks(registerAfter:)`; `restoreAppBackup` kaydı ayarlar uygulanınca (ya da hata halinde `finally`'de) başlatır. | `7c3e28a` ayarları sona aldığında kayıt eski `autoFullText` ile başlıyordu (gövde final işaretlenip hiç çıkarılmıyordu) — bu çalışmanın kendi regresyonu, review'da yakalandı. | Kırmızı-yeşil test. | Geri yüklenen yer imleri doğru tam metin tercihiyle hazırlanır. | revert |
| `4bf9679` | TH-006 | `{n}` sabit sayılı tekrar da tekrar sayılır. | `1817ad8` yalnız `{n,}`/`{n,m}`'yi sayıyordu; eski guard'ın reddettiği `(a+){12}$` yeniden kabul ediliyordu — bu çalışmanın kendi regresyonu, review'da yakalandı. | 2 yeni red durumu (kırmızı-yeşil). | — | revert |
| `a535a21` | TH-012 | 22 masaüstü testi linux varyantıyla gerçekten koşuyor; 10'u açık `skip` + gerekçe. | Boşa geçen testler gerçek kapsama sanılıyordu; atlananlar artık raporda görünür. | Tam paket: 1116 geçti, 10 atlandı. | Yok. | revert |
| `a701e04`, `5018d40` | — | Benchmark sweep'i ≤5.000 kayıtla sınırlandı (baseline'da 25k sweep saatler sürüyordu); nav testinin dokunulan çağrıları formatlandı. | — | — | Yok. | revert |

Yeni bağımlılık eklenmedi.
