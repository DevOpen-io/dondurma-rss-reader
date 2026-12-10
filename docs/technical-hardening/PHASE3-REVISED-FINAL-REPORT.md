# Phase 3 — Bağımsız inceleme eki: sonuç raporu

[Teknik sağlamlaştırma dizini](README.md) · [ADR-002](ADR-002-journaled-archive.md) · [Maksimum performans](MAX-PERFORMANCE.md) · Ham veri: [benchmarks/phase3/](benchmarks/phase3/)

- **Kapsam:** `b04b789` commit'inin bağımsız incelemesindeki A–G bulguları.
- **Not:** Bu çalışmaya yalnız ek (addendum) verildi. Ekin atıf yaptığı "Phase 3 Revised" ana görev metni bu oturumda ve repoda yoktu; rapor eki esas alır.
- **Dal:** `feat/technical-hardening`. Main'e merge yok, release yok, tag yok, sürüm değişmedi.
- **Ortam:** Aksi yazılmadıkça host VM, JIT (`flutter test`), i7-13650HX, NVMe, btrfs. Bu sayılar telefon sayısı değildir.

## Durum özeti

**Depolama mimarisi READY değildir.** Ek, beş özelliğin bağımsız doğrulanmasını şart koşuyor: onaylanmış yazımın dayanıklılığı, eşzamanlı görünürlük, başarısız yazımın kurtarılması, sınırlı kaynak kullanımı ve migration davranışı. Bu raporda hepsi için test ve ölçüm var, ama bağımsız doğrulamaları yapılmadı. Windows/macOS'ta yeni native kod (paylaşımlı kilit, kapı kilidi, boş alan sorgusu) hiç koşmadı. Android'de yeni sürüm koşmadı.

| Bulgu | Sonuç | Commit |
|---|---|---|
| A. Başarısız yazımın çağırana iletilmesi | Doğrulandı, düzeltildi | `8dc563f`, `993961d` |
| B. Commit'lenmemiş frame'in okuyucuya görünmesi | **Doğrulandı, ekin tahmininden ağır: onaylanmış veri kaybı.** Düzeltildi | `8dc563f`, `993961d` |
| B'. Okuyucu kilidinin yazarı aç bırakması (düzeltmenin yan etkisi) | Doğrulandı, düzeltildi | `993961d` |
| C. Uzun görülmemiş kuyruğun UI isolate'ini tutması | Doğrulandı, düzeltildi | `fdb5625`, `993961d` |
| D. Bakım sırasında disk alanı güvenliği | Doğrulandı (artık geçici dosya, kontrolsüz deneme), düzeltildi | `fdb5625` |
| E. Bellek verimli mimari karşılaştırması | Aşağıda; ölçülenler ve ölçülmeyenler ayrı | — |
| F. Gerçek kullanıcı performansı | Aşağıda | — |

## Tutarlılık garantileri (düzeltmeden sonra)

Bu garantiler diskin `fsync`'e uyduğu varsayımına dayanır. Bu varsayım donanıma bağlıdır ve burada doğrulanmadı.

1. **Onaylanan yazım dayanıklıdır.** `StoreWriteResult.applied` dönmeden önce frame log'a yazılmış ve `flush` (fsync) edilmiştir.
2. **Onaylanmayan yazımın durumu sonucuyla bellidir.**
   - `rejected`: hiçbir şey yazılmadı (yaşam döngüsü çiti ya da sözleşme reddetti).
   - `failed`: commit edilmedi. Kilit alınamadı, ya da yazım başarısız oldu ve geri alma (`truncate` + `flush`) başarılı oldu. Arşiv okunamıyorsa da bu sonuç döner.
   - `unknown` (yeni): flush başarısız oldu **ve** geri alma da başarısız oldu. Yazım kalıcı olabilir ve daha sonra görünür hâle gelebilir. Çağıranlar bunu `failed` gibi tekrar denenebilir sayar, asla başarı saymaz.
   - Süreç, flush'tan sonra ama sonuç dönmeden ölürse yazım commit'lidir ve sonraki yüklemede görünür. Testi: *a frame flushed but never acknowledged survives a restart*.
3. **Atomiklik.** Bir mutasyon (`mutateMany` dahil) tek frame'dir: ya tamamı uygulanır ya hiçbiri. Katlanmış kuyruk tek senkron adımda uygulanır.
4. **Görünürlük.** Okuyucu yalnız commit'lenmiş frame'leri görür. Dosyaları paylaşımlı kernel kilidi altında okur; yazar ekleme, flush ve olası geri alma boyunca özel kilidi tutar.
5. **Bayatlık sınırı.**
   - Önbelleği olan okuyucu kilit meşgulken beklemez. Son yakaladığı commit'li görüntüyü döner: o an süren ve henüz bitmemiş yazımı görmez. Diğer isolate'lerin bitmiş ama okuyucunun henüz yakalamadığı yazımlarını da görmeyebilir; bunları bir sonraki okumada görür.
   - Okuyucunun gördüğü durum geriye gitmez: her yakalama bir öncekinin üstüne kurulur.
   - Önbelleği olmayan okuyucu yazarı en çok 10 sn bekler, sonra fail closed olur (boş/null).
6. **Aynı isolate.** Bir isolate kendi onaylanmış yazımını hemen okur.
7. **Yazar önceliği.** Bekleyen yazar varken yeni okuyucu paylaşımlı kilide girmez. Okuyucular üst üste binerek yazarı aç bırakamaz.

Checksum'ı tutan frame, commit'lenmiş frame demek değildir. Commit'in ölçütü, frame'in özel kilit altında flush edilmiş ve geri alınmamış olmasıdır. Bunu okuyucuya kilit garanti eder; checksum yalnız yarım yazımı ayırt eder.

## A. Başarısız yazımın çağırana iletilmesi

**Sonuç:** Doğrulandı.

**Yeniden üretme:** [`test/membership_write_failure_test.dart`](../../test/membership_write_failure_test.dart). Gerçek dosyalar ve gerçek kernel kilidi kullanılıyor. Hata enjeksiyonu `DelegatingJournal` sarmalayıcısıyla yapılıyor: frame dosyaya ulaşıyor, sonra flush hata veriyor. Senaryolar: disk dolu (her ekleme başarısız), tek seferlik hata, flush + geri alma hatası (`unknown`), başka bir örneğin tuttuğu kilit (zaman aşımı), yaşam döngüsü çiti.

**Kök neden:** `TempCacheMembership.reconcile` her yazımı bekliyor ama sonucunu yok sayıyor ve mantıksal seçimi dönüyordu. Yorum satırı "başarısız kayıt yine de snapshot'a düşer" diyordu. Bu, eski tek dosyalı tasarımda bile doğru değildi.

**Çözüm:**

- `reconcile` artık `MembershipPass` döner. İçinde `selected` (mantıksal üyelik), `unsettled` (kalıcı durumu farklı olabilecek kayıtlar) ve `fenced` (bir reset geçişi kesti) var.
- `failed` ve `unknown` yazımlar geçişin sonunda aynı epoch ile bir kez yeniden denenir. Mutasyonlar mevcut kayıt üzerinde yeniden planlandığı için idempotenttir; silinmiş veri geri gelmez, çünkü epoch çiti korunur.
- Yeniden deneme ilk tekrar hatada durur; kalanlar doğrudan `unsettled` raporlanır. Kilit 2 sn zaman aşımına düşüyorsa, öğe başına iki kez 2 sn beklenmez.
- `clearCache` artık `bool` döner. Çit yükseltilemediyse veya bir geçici sahiplik kalıcı olarak kaldırılamadıysa `false` döner. Ayarlar ekranı o zaman başarı yerine hata gösterir (`cacheClearFailed`, en/tr/es).

**Çağıran tablosu:**

| Çağıran | Önce | Sonra |
|---|---|---|
| `TempCacheMembership.reconcile` (kayıt, sahiplik silme, ilk görülme) | Sonuç yok sayılıyordu; seçim "kaydedildi" gibi dönüyordu | `MembershipPass`; bir yeniden deneme; `unsettled` raporlanır |
| `FeedProvider.clearCache` → ayarlar ekranı | Her zaman "temizlendi" | Yalnız kalıcı başarıda "temizlendi" |
| `FeedProvider._writeCachedItems`, arka plan `reconcile` | Sonuç yok sayılıyor | Değişmedi: kendini onaran geçişler. Satır etiketleri kalıcı kayıtlardan türetiliyor; yanlış "kaydedildi" iddiası yok |
| `BookmarkProvider` kayıt ve sahiplik silme | `failed` dışındaki her şey başarı sayılıyordu | `retryable` (`failed`/`unknown`) yeniden denenir; yalnız `applied` başarıdır |
| `ArticleCleanupService` | Yalnız `failed` engelliyordu | `unknown` da sert silme aşamasını engeller |
| `ArticlePreparationService` gövde commit'i (`:606`) | Sonuç yok sayılıyor | Değişmedi: kayıt kalıcı olarak `pending` kalır, sonraki geçiş yeniden dener; arayüz "yalnız bu oturumda" notunu gösterir |
| `ArticlePreparationService._commitPiece` (`:731`) | Sonuç yok sayılıyor | Değişmedi: yayımlanmış ama manifeste girmemiş dosya öksüz kalır; temizlik onu siler, sonraki geçiş yeniden indirir |
| `article_status.dart:251` (eksik dosya düzeltmesi) | Sonuç yok sayılıyor | Değişmedi: dönen durum bellekte düzeltilmiş kayıttan gelir (dosya gerçekten yok); kalıcı düzeltme sonraki okumada tekrarlanır |
| `FeedProvider.retrySaveArticle` | Sonuç yok sayılıyor | Değişmedi: hemen ardından durumlar kalıcı kayıtlardan yenilenir |

**Durumların ayrımı:** `applied` = commit'lendi, `rejected` = yaşam döngüsü politikası reddetti, `failed` = commit'lenmedi (tekrar denenebilir), `unknown` = sonuç bilinmiyor. "Kalıcı hata" ayrı bir değer değildir. Okunamayan arşiv de `failed` döner, çünkü hiçbir çağıran iki durumu farklı ele almıyor: ikisinde de sınırlı deneme sonrası `unsettled` raporlanıyor.

**Kalan risk:**

- Geçişin kendisinde (yeniden denemeden önce) kilit sürekli zaman aşımına düşüyorsa, öğe başına bir 2 sn bekleme hâlâ var.
- `_enqueueGuarded`, bir reset çiti mutasyon commit'lendikten sonra gelirse `rejected` döner. Yazım aslında commit'lenmiştir; reset onu siler. Değiştirilmedi.

## B. Commit'lenmemiş journal frame'inin okuyucuya görünmesi

**Sonuç:** Doğrulandı, ekin tahmininden ağır.

**Yeniden üretme:** [`test/journal_visibility_test.dart`](../../test/journal_visibility_test.dart). İki depo örneği aynı dosyaları ayrı dosya tanımlayıcılarıyla açıyor; bu, iki isolate ile kilit düzeyinde aynı. Yazarın eklemesi dosyaya ulaşıyor, bu sırada okuyucu okuyor, sonra flush hata veriyor ve yazar log'u geri kesiyor. Ardından başka bir yazar farklı uzunlukta bir frame commit'liyor (kısa, aynı uzunluk, uzun).

Düzeltmeden önce gözlenen:

| Senaryo | Okuyucu ne gördü |
|---|---|
| Ekleme sürerken okuma | Geri alınacak değeri (`reverted`) gördü |
| Geri almadan sonra aynı uzunlukta commit | Commit'lenen değeri hiç görmedi, `reverted` göstermeye devam etti |
| Geri almadan sonra daha uzun commit, ardından okuyucu yazdı | Okuyucu commit'lenmiş frame'in ortasından okudu, kuyruğu "yarım" sandı ve kesti. Taze yüklemede `a=null b=null`: **iki onaylanmış yazım kayboldu**, arşiv bozuldu |

**Kök neden:**

- Okuyucular kilitsizdi ve ofset ilerlemesine güveniyordu. Checksum'ı tutan bir frame'i commit'li sayıyorlardı. Oysa flush'ı başarısız olan ve geri alınan frame de checksum'ı tutar.
- Geri alma sonrası yeni frame aynı ofsetten başlıyordu. Okuyucunun ofseti artık bir frame sınırı değildi. Kilit altında yazan okuyucu bu ofsetten "yarım kuyruk" kesimi yapıyordu.

**Çözüm:**

- Okuyucular snapshot generation'ını ve log kuyruğunu, soğuk yüklemede de dosyaları, paylaşımlı kernel kilidi altında okur. Native ABI 2'de `lifecycle_mutex_try_lock_shared` var: POSIX'te `flock(LOCK_SH)`, Windows'ta paylaşımlı `LockFileEx`.
- Yazar ekleme, flush ve geri alma boyunca özel kilidi tutar. Böylece okuyucu yalnız commit'li frame görür ve ofseti her zaman commit'li bir frame sınırıdır.
- Kilit yalnız dosya okunurken tutulur; JSON çözme kilitsizdir. 10k arşivin çözümü 1 sn'yi aşıyor ve yazarlar 2 sn'de zaman aşımına düşüyor.
- Önbelleği olan okuyucu beklemez (tek deneme). Önbelleği olmayan bekler.
- Geri alma da başarısız olursa sonuç `unknown` olur.

**Yan etki ve düzeltmesi (B'):** Paylaşımlı kilit, okuyucular üst üste bindiğinde yazarı aç bırakıyordu. Ölçüm: [`tool/benchmarks/phase3_journal_bench_test.dart`](../../tool/benchmarks/phase3_journal_bench_test.dart), başka bir isolate'te 100 yazım.

| Okuyucu döngüsü | Önce: başarısız yazım | Önce: yazım medyan / p95 / max | Sonra: başarısız | Sonra: medyan / p95 / max |
|---:|---:|---|---:|---|
| 1 | 0 | 9,9 / 39,9 / 72,0 ms | 0 | 3,9 / 5,4 / 15,2 ms |
| 4 | **72/100** (zaman aşımı) | 63,9 / 1.595,6 / 1.837,4 ms | **0** | 4,0 / 6,2 / 7,9 ms |

Çözüm yazar öncelikli kapıdır:

- Yazar, ana kilidi beklerken ve tutarken `.flock.gate` kilidini özel olarak tutar.
- Okuyucu kapıyı yalnız ana kilidi paylaşımlı alana kadar tutar.
- Bekleyen yazar varken yeni okuyucu içeri girmez; önbellek görüntüsüyle döner.
- Deterministik testi: *a waiting writer keeps new readers out*.

**B'nin bedeli** (1 tur; önceki değerler [journal/run1–3](benchmarks/journal/) medyanları):

| İşlem | 1k önce | 1k sonra | 10k önce | 10k sonra |
|---|---:|---:|---:|---:|
| Sıcak okuma | 0,26–0,29 ms | 0,34 ms | 0,27–0,29 ms | 0,44 ms |
| Meta güncelleme | 1,23–1,35 ms | 1,31 ms | 1,26–1,47 ms | 1,42 ms |
| Gövde güncelleme | 2,04–2,37 ms | 2,10 ms | 2,99–3,69 ms | 2,66 ms |
| Soğuk okuma | 138,7–142,5 ms | 141,5 ms | 1.446–1.556 ms | 1.431 ms |

Sıcak okuma her seferinde iki dosya açıp kilitliyor; maliyeti +0,07–0,16 ms. Yazımlar gürültü içinde değişmedi. Ham veri: [benchmarks/phase3/scaling/](benchmarks/phase3/scaling/).

**Regresyon testleri:**

- Yeniden üretme 6 varyantla: kuyruk uzunluğu × aradaki okuma.
- Ekleme sürerken okuma.
- Önbelleği olan okuyucu beklemez, olmayan bekler.
- Flush'lı ama onaylanmamış frame yeniden başlatmadan sonra görünür.
- Başarısız geri alma `unknown` döner.
- Bekleyen yazar yeni okuyucuları dışarıda tutar.

Okuyucu kilidi ve kapı kaldırılınca bu testler kırmızıya dönüyor (mutasyon kontrolü yapıldı).

**Kalan risk:**

- Windows ve macOS'ta paylaşımlı `LockFileEx`, kapı kilidi ve `GetDiskFreeSpaceExW` hiç koşmadı. CI adımı eklendi, ama koşması bir sonraki yetkili push'a bağlı.
- Bu dosya tanımlayıcısı düzeyindeki kilit yarışları tek isolate'te iki örnekle sınandı. Gerçek iki isolate ile 40+40 yazım testi daha önce geçmişti ve yine geçiyor (`writers in another isolate`), ama B senaryosu iki isolate arasında ayrıca koşturulmadı.

## C. Sınırlı kuyruk yakalama

**Sonuç:** Doğrulandı.

**Yöntem:** Okuyucu sıcak görüntüyü tutuyor. Başka bir örnek K frame yazıyor (meta yaması, 20'lik toplu yama, gövde değişimi). Sonra okuyucu bir kayıt okuyup tüm listeyi alıyor. Ölçülenler: kuyruk boyutu, çözme+doğrulama süresi, okuma süresi, ilk kullanılabilir listeye kadar geçen süre, UI isolate'inin en uzun bloklanması. 1k gerçekçi kayıt (snapshot 21,1 MB); log'un varsayılan sıkıştırma eşiği de snapshot boyutu, yani her senaryo gerçek kullanımda oluşabilir.

| Senaryo | Kuyruk | Çözme+doğrulama | Önce: okuma / UI donması / liste | Sonra: okuma / UI donması / liste |
|---|---:|---:|---|---|
| meta ×100 | 7,6 KB | 0,6 ms | 1,3 / 14,1* / 13,8 ms | 1,1 / 14,1* / 13,6 ms |
| meta ×1.000 | 76 KB | 2,6 ms | 6,7 / 6,9 / 12,0 ms | 11,3 / 7,2 / 18,5 ms |
| meta ×10.000 | 763 KB | 10,3 ms | 23,9 / 24,1 / 28,7 ms | 22,2 / **5,6** / 28,2 ms |
| toplu20 ×1.000 | 1,2 MB | 16,1 ms | 45,2 / 45,3 / 49,6 ms | 22,7 / **4,3** / 27,3 ms |
| toplu20 ×10.000 | 12,4 MB | 156 ms | 384 / **381** / 389 ms | 204 / **5,2** / 209 ms |
| gövde ×100 | 2,1 MB | 20,2 ms | 14,8 / 13,6 / 20,9 ms | 13,9 / 4,4 / 18,4 ms |
| gövde ×1.000 | 20,6 MB | 115 ms | 131 / **128** / 138 ms | 141 / **6,3** / 147 ms |

\* Donma ölçümü listeyi de kapsıyor; 1k kaydın `listRecords` çözümü tek başına ~5–13 ms. 100 frame'de donmanın tamamı listeden geliyor.

**Kök neden:** Görülmemiş kuyruk UI isolate'inde frame frame çözülüp uygulanıyordu.

**Çözüm:**

- 64 KiB'tan uzun kuyruk yardımcı isolate'te tek bir delta'ya katlanır (`foldJournalFrames`). Aynı anahtardaki ardışık değişiklikler birleşir.
- UI isolate'inde yalnız birleşik delta, tek senkron adımda uygulanır. Maliyeti frame sayısıyla değil, dokunulan kayıt sayısıyla sınırlıdır.
- Kısmi uygulama yayımlanmaz. Katlama bozuk bir frame'e rastlarsa hiçbir şey uygulanmaz ve tam yeniden yüklemeye düşülür. Önceden var olması gereken kayıtlar (`q`) hiçbir değişiklikten önce kontrol edilir.
- Aynı kuyruğu okuyan eşzamanlı okuyucular tek bir katlamayı paylaşır.
- "İptal edilebilir": yardımcı isolate'in işi kesilmez, ama sonucu önbellek bu arada değişmişse atılır.

**Doğruluk testleri:** [`test/journal_fold_test.dart`](../../test/journal_fold_test.dart).

- 20.000 rastgele dizide katlama, sırayla uygulamayla birebir aynı. 3.462 dizi geçerliydi ve aynı durumu verdi; 16.538 dizi bozuk log'du ve ikisi de reddetti.
- Yarım son frame dışarıda bırakılıyor.
- Uzun kuyruğu yakalayan okuyucu, sıfırdan yüklemeyle aynı durumu görüyor.
- Eşzamanlı okuyucular tek katlama yapıyor.
- Katlama devre dışı bırakılınca ve paylaşım kapatılınca testler kırmızıya dönüyor.

**Ölçülmeyenler:**

- Tepe bellek ayırma (allocation) ölçülmedi. Yalnız RSS farkı var; GC yüzünden negatif de çıkabiliyor (ham JSON'da `rss_delta_bytes`).
- "Arayüz arka plandayken hazırlık" ve "uzun süre sonra ön plana dönme" gerçek uygulamada ölçülmedi. Yukarıdaki senaryolar bunların depolama kısmını modelliyor.
- Yardımcı isolate'in GC duraklamalarını UI isolate'iyle paylaşıp paylaşmadığı Android'de kontrol edilmedi; bkz. F.

## D. Sıkıştırmada disk alanı güvenliği

**Sonuç:** Doğrulandı. Tepe disk kullanımı ölçüldü; temizlenmeyen geçici dosya ve kontrolsüz yeniden deneme bulundu.

**Yöntem:** Yardımcı bir isolate arşiv dizinindeki dosya boyutlarını sürekli topluyor (her işlemde 24–54 bin örnek). 1k gerçekçi kayıt.

| İşlem | Önce | Tepe | Sonra | Tepedeki dosyalar |
|---|---:|---:|---:|---|
| v2 → v3 migration | 21,1 MB | **42,3 MB** | 21,1 MB | v2 + yeni snapshot (geçici); sonra v2 boşaltılır |
| Sıkıştırma (log = snapshot boyutu) | 42,3 MB | **63,5 MB** | 21,1 MB | eski snapshot + eski log + yeni snapshot (geçici) |
| Yarıda kalmış sıkıştırmadan sonra açılış (önce) | 42,3 MB | 42,3 MB | **42,3 MB** | 21 MB'lık geçici dosya hiç silinmiyor |
| Aynısı (sonra) | 42,3 MB | 42,3 MB | **21,1 MB** | geçici dosya ilk kilitte silindi |

En kötü durum arşivin yaklaşık **3 katı** (sıkıştırma). Kararlı durumdaki snapshot + log boyutu en yüksek değer değildir.

Bulunanlar:

1. Öldürülen bir sürecin geçici snapshot'ı (`*.tmp.<token>`) sonsuza kadar kalıyordu.
2. Sıkıştırma başarısız olunca (ör. disk dolu) eşik aşıldığı için her eklemede yeniden deneniyordu. 200 yazımda 200 deneme ölçüldü; 10k'da her biri kilit altında ~3 sn tam yeniden yazım demek.
3. Başarısız sıkıştırma önbelleği geçersiz kılıyordu; her yazım bir de tam yeniden yükleme yapıyordu.

**Çözüm:**

- **Boş alan kontrolü:** Migration ve sıkıştırma, yazmaya başlamadan önce boş alanı sorar (yeni native `lifecycle_free_bytes`: POSIX `statvfs`, Windows `GetDiskFreeSpaceExW`). Gereken = yeni kopyanın üst sınırı + 8 MiB pay; yer yoksa hiç yazmadan reddeder. Migration reddedilirse v2'ye dokunulmaz ve sonraki açılış yeniden dener.
- **Bekleme süresi:** Başarısız sıkıştırma, log 1 MiB daha büyüyene kadar yeniden denenmez. Önbellek geçerli kalır: yayımlanmış bir snapshot sonraki generation'ı taşır ve bir sonraki okumada fark edilir.
- **Geçici dosya temizliği:** Örnek başına ilk özel kilitte, yalnız bu arşivin snapshot ve log adına uyan `*.tmp.<sayı>-<sayı>[-<sayı>]` dosyaları silinir.
  - Neden güvenli: bu tür her dosya tek bir özel kilit bölümü içinde oluşturulup ya yeniden adlandırılır ya silinir. Kilidi tutan örnek varken hiçbiri kullanımda değildir. Hiçbir yükleme veya kurtarma geçici dosya okumaz; yalnız snapshot ve log'a güvenilir.
  - Bu önerme ancak geçici dosya yazımı kilit dışına taşınmadıkça doğrudur; bkz. kalan riskler.

**Testler:** [`test/journal_maintenance_test.dart`](../../test/journal_maintenance_test.dart).

- Boş alan sorgusu gerçek diskte çalışıyor.
- Yer yokken sıkıştırma 200 yazımda en çok 2 kez denendi (öncesi 200); hiçbir yazım kaybolmadı; yer açılınca sıkıştırma yapıldı.
- Yer yokken migration v2'yi değiştirmedi, sonra tamamlandı.
- Ölü bakımın geçici dosyaları silindi; başka adlar (v2'nin geçicisi, ilgisiz dosyalar, token'a uymayanlar) silinmedi.
- Bekleme süresi ve alan kontrolü kaldırılınca testler kırmızıya dönüyor.

**Kalan risk:**

- 10k kayıtta sıkıştırma kilidi ~2,8 sn tutuyor. Bu, yazarların 2 sn zaman aşımını aşıyor: o sırada arka plan yazımı `failed` döner ve yeniden dener. Önbelleği olmayan okuyucular bekler.
  - Kilit dışında snapshot kurup kilit altında yalnız yayımlamak denenmedi. Bu, geçici dosya temizliğinin güvenlik önermesini değiştirir ve kilit altında "değişmedi mi" doğrulaması (uzunluk + son frame başlığı) gerektirir.
- Disk tamamen dolarsa log'a ekleme de başarısız olur. Yazım `failed` döner, veri kaybı olmaz.

## E. Bellek verimli depolama mimarisi

_Bu bölüm henüz tamamlanmadı._

## F. Gerçek kullanıcı performansı

_Bu bölüm henüz tamamlanmadı._

## Kalan riskler (toplu)

- Depolama mimarisi READY değil (bkz. durum özeti).
- Windows/macOS'ta yeni native kod koşmadı; Android'de yeni sürüm koşmadı.
- 10k kayıtta sıkıştırma kilidi > 2 sn.
- Tüm sayılar host JIT; telefon için taban iddia edilmez.
