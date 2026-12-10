# Phase 3 — Bağımsız inceleme eki: sonuç raporu

[Teknik sağlamlaştırma dizini](README.md) · [ADR-002](ADR-002-journaled-archive.md) · [Maksimum performans](MAX-PERFORMANCE.md) · Ham veri: [benchmarks/phase3/](benchmarks/phase3/)

- **Kapsam:** `b04b789` commit'inin bağımsız incelemesindeki A–G bulguları.
- **Not:** Bu çalışmaya yalnız ek (addendum) verildi. Ekin atıf yaptığı "Phase 3 Revised" ana görev metni bu oturumda ve repoda yoktu; rapor eki esas alır.
- **Dal:** `feat/technical-hardening`. Main'e merge yok, release yok, tag yok, sürüm değişmedi.
- **Ortam:** Aksi yazılmadıkça host VM, JIT (`flutter test`), i7-13650HX, NVMe, btrfs. Bu sayılar telefon sayısı değildir.

## Durum özeti

**Depolama mimarisi READY değildir.**

- Ek, beş özelliğin bağımsız doğrulanmasını şart koşuyor: onaylanmış yazımın dayanıklılığı, eşzamanlı görünürlük, başarısız yazımın kurtarılması, sınırlı kaynak kullanımı ve migration davranışı. Bu raporda hepsi için test ve ölçüm var, ama bağımsız doğrulamaları yapılmadı.
- "Sınırlı kaynak kullanımı" ayrıca **sağlanmıyor**: journal, arşivin tamamını isolate başına bellekte tutuyor (50k'da 3,5 GB, E bölümü).
- Windows/macOS'ta yeni native kod (paylaşımlı kilit, kapı kilidi, boş alan sorgusu) hiç koşmadı.
- Android'de yalnız emülatörde (Android 17, x86_64) koştu; gerçek cihazda koşmadı.

| Bulgu | Sonuç | Commit |
|---|---|---|
| A. Başarısız yazımın çağırana iletilmesi | Doğrulandı, düzeltildi | `8dc563f`, `993961d` |
| B. Commit'lenmemiş frame'in okuyucuya görünmesi | **Doğrulandı, ekin tahmininden ağır: onaylanmış veri kaybı.** Düzeltildi | `8dc563f`, `993961d` |
| B'. Okuyucu kilidinin yazarı aç bırakması (düzeltmenin yan etkisi) | Doğrulandı, düzeltildi | `993961d` |
| C. Uzun görülmemiş kuyruğun UI isolate'ini tutması | Doğrulandı, düzeltildi | `fdb5625`, `993961d` |
| D. Bakım sırasında disk alanı güvenliği | Doğrulandı (artık geçici dosya, kontrolsüz deneme), düzeltildi | `fdb5625` |
| E. Bellek verimli mimari karşılaştırması | Doğrulandı (bellek arşivle doğrusal); karşılaştırma ölçüldü, mimari seçilmedi | ölçüm verisi |
| F. Gerçek kullanıcı performansı | Android donmasının kökü depolama değil (kontrollü); büyüyen `feeds.hive` bulundu ve düzeltildi | `84c0b91` |

## Tutarlılık garantileri (düzeltmeden sonra)

Bu garantiler diskin `fsync`'e uyduğu varsayımına dayanır. Bu varsayım donanıma bağlıdır ve burada doğrulanmadı.

1. **Onaylanan yazım dayanıklıdır.** `StoreWriteResult.applied` dönmeden önce frame log'a yazılmış ve `flush` (fsync) edilmiştir.
2. **Onaylanmayan yazımın durumu sonucuyla bellidir.**
   - `rejected`: hiçbir şey yazılmadı (yaşam döngüsü çiti ya da sözleşme reddetti).
   - `failed`: commit edilmedi. Kilit alınamadı, ya da yazım başarısız oldu ve geri alma (`truncate` + `flush`) başarılı oldu. Arşiv okunamıyorsa da bu sonuç döner.
   - `unknown` (yeni): flush başarısız oldu **ve** geri alma da başarısız oldu. Yazım kalıcı olabilir ve daha sonra görünür hâle gelebilir. Çağıranlar bunu `failed` gibi tekrar denenebilir sayar, asla başarı saymaz.
   - Süreç, frame log'a ulaştıktan sonra ama sonuç dönmeden ölürse sonuç onaylanmamıştır ("belki uygulandı"). Flush tamamlandıysa frame commit'lidir. Flush'tan önce öldüyse baytlar çökmeden sonra kalabilir ya da kalmayabilir; kalırsa tam frame olarak yeniden oynatılır. İki durum da test edildi: *a whole frame left by a writer that died before acknowledging (after/before its flush) replays on restart*. Yarım kalan frame ise yok sayılır ve kesilir.
3. **Atomiklik.** Bir mutasyon (`mutateMany` dahil) tek frame'dir: ya tamamı uygulanır ya hiçbiri. Katlanmış kuyruk tek senkron adımda uygulanır.
4. **Görünürlük.** Okuyucu yalnız commit'lenmiş frame'leri görür. Dosyaları paylaşımlı kernel kilidi altında okur; yazar ekleme, flush ve olası geri alma boyunca özel kilidi tutar.
5. **Bayatlık.**
   - Önbelleği olan okuyucu kilit meşgulken beklemez. Son yakaladığı commit'li görüntüyü döner: o an süren yazımı görmez, diğer isolate'lerin bitmiş ama henüz yakalanmamış yazımlarını da görmeyebilir.
   - **Yazım patlaması sırasında bayatlığın bir üst sınırı garanti edilmez.** Ölçüm (başka isolate'te art arda 300 yazım, okuyucu döngüsü, 2 koşu): okuyucunun gerisinde kaldığı yazım sayısı medyan 0, p95 1–2, en fazla 4–8. Patlama bitince ilk okuma son yazımı gördü.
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
- `clearCache` artık `bool` döner. Çit yükseltilemediyse veya bir geçici sahiplik kalıcı olarak kaldırılamadıysa `false` döner. Ayarlar ekranı o zaman başarı yerine hata gösterir (`cacheClearFailed`, en/tr/es). **`false` → hata mesajı yolunun kendi testi yok;** `MembershipPass.settled` mantığı testli, ekrandaki dal değil.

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
- Bu dosya tanımlayıcısı düzeyindeki kilit yarışları tek isolate'te iki örnekle sınandı. Gerçek iki isolate ile 40+40 yazım testi daha önce geçmişti ve yine geçiyor (`writers in another isolate`), ama B senaryosu iki isolate arasında ayrıca koşturulmadı. Android emülatöründe (AOT) okuyucu kilidiyle 40+40 eşzamanlı yazım (5/5 koşu) ve okuma yükü altında 50 yazım (0 başarısız) geçti.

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

- **Boş alan kontrolü:** Migration ve sıkıştırma, yazmaya başlamadan önce boş alanı sorar (yeni native `lifecycle_free_bytes`: Linux/Android `statvfs`, Windows `GetDiskFreeSpaceExW`). Gereken = yeni kopyanın tahmini + 8 MiB pay. Tahmin migration'da v2 boyutu, sıkıştırmada mevcut snapshot boyutu; yer yoksa hiç yazmadan reddeder.
  - `snapshot + log` istemek, alan açacak sıkıştırmayı sonsuza dek reddedebilirdi; bu yüzden kullanılmadı.
  - Tahmin az çıkarsa yazım ENOSPC ile güvenle başarısız olur: geçici dosya silinir, commit'li hiçbir şeye dokunulmaz.
  - Migration reddedilirse v2'ye dokunulmaz ve sonraki açılış yeniden dener.
  - **Apple'da (iOS/macOS) sorgu yapılmaz.** `statvfs` Apple'ın gerekçe isteyen API listesinde ("disk space"), uygulamada ise hiç `PrivacyInfo.xcprivacy` yok. Bildirim eklemek Xcode projesini değiştirmek demek; bu bir sürüm işi olduğu için yapılmadı. Apple'da kontrol devre dışı; dolu diskte yazım yine güvenle başarısız olur. **Sürüm riski:** uygulama gizlilik bildirimi olmadan gönderilirse, eklentilerin ve bu kodun kullandığı gerekçeli API'ler için App Store uyarısı alabilir; bu ayrıca denetlenmedi.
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

**Sonuç:** Doğrulandı. Journal, yazım maliyetini çözdü ama arşivin tamamını (gövdeler dahil) bellekte çözülmüş tutuyor. Bellek ve soğuk yükleme kayıt sayısıyla doğrusal büyüyor. **Burada mimari seçilmedi;** aşağıdakiler karar için ölçümlerdir.

**Yöntem:**

- Aynı sentetik veri seti: gövde medyanı 16 KiB, çiftler Türkçe. Disk btrfs; her ölçekten önce ham `append+fsync` ölçüldü ve tohumlamadan sonra `sync` çağrıldı.
- Journal `flutter test` (JIT) içinde koştu: [`tool/benchmarks/phase3_memory_bench_test.dart`](../../tool/benchmarks/phase3_memory_bench_test.dart).
- SQLite, uygulamanın `pubspec.yaml`/`pubspec.lock`'una dokunmadan scratch'te ayrı bir Dart paketinde koştu: `sqlite3` 2.9.4, sistem SQLite 3.54.1, WAL + `synchronous=FULL` (her commit fsync'li, journal'la aynı dayanıklılık). Meta veri ve gövdeler ayrı tablolarda; liste gövdelere dokunmuyor.
- "Hibrit" varyant: meta veri SQLite'ta, gövdeler ayrı dosyalarda.
- Kaynak ve kilit dosyası: [benchmarks/phase3/arch/](benchmarks/phase3/arch/) (`sqlite_bench.dart.txt`).
- Süreçlerin taban RSS'leri farklı (flutter test ~400 MB, dart ~310 MB). Bu yüzden bellek için **ilk listeden sonraki RSS artışı** karşılaştırılır.

| Kayıt | Varyant | Disk | Soğuk ilk liste | RSS artışı | Soğuk arama | Sıcak arama | Gövde okuma | Meta güncelleme | Gövde güncelleme | Bakım |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1k | Journal (mevcut) | 21 MB | 195 ms | 98 MB | 159 ms | 0,32 ms | 0,32 ms* | 1,21 ms | 1,50 ms | 298 ms (sıkıştırma) |
| 1k | SQLite | 23 MB | 9,8 ms | ~0 | 0,32 ms | 0,017 ms | 0,053 ms | 0,87 ms | 1,13 ms | 4 ms (checkpoint) |
| 1k | SQLite + gövde dosyaları | 21 MB | 9,3 ms | ~0 | 0,33 ms | 0,017 ms | 0,041 ms | 0,95 ms | 1,14 ms | 2 ms |
| 10k | Journal | 214 MB | 1.623 ms | 757 MB | 1.470 ms | 0,26 ms | 0,26 ms* | 1,19 ms | 1,70 ms | 2.854 ms |
| 10k | SQLite | 232 MB | 31,5 ms | 0,1 MB | 0,35 ms | 0,016 ms | 0,073 ms | 0,99 ms | 1,11 ms | 5 ms |
| 25k | Journal | 537 MB | 3.924 ms | 1.766 MB | 3.766 ms | 0,27 ms | 0,27 ms* | 1,12 ms | 1,67 ms | 7.497 ms |
| 25k | SQLite | 582 MB | 65,7 ms | 0,8 MB | 0,42 ms | 0,017 ms | 0,082 ms | 0,96 ms | 1,24 ms | 5 ms |
| 50k | Journal | 1.079 MB | 8.260 ms | 3.543 MB | 8.132 ms | 0,29 ms | 0,29 ms* | 1,09 ms | 1,79 ms | 16.122 ms |
| 50k | SQLite | 1.169 MB | 147 ms | 26,7 MB | 0,53 ms | 0,016 ms | 0,078 ms | 0,86 ms | 1,21 ms | 6 ms |
| 100k | SQLite | 2.333 MB | 302 ms | 46,2 MB | 0,64 ms | 0,018 ms | 0,083 ms | 4,22 ms** | 1,96 ms | 5 ms |
| 100k | SQLite + gövde dosyaları | 2.162 MB | 292 ms | 6,1 MB | 0,66 ms | 0,017 ms | 0,039 ms | 3,08 ms** | 3,53 ms | 4 ms |

\* Journal'da arama gövdeyi de döndürür; ayrı bir gövde okuması yoktur.
\*\* Bu koşudan önceki ham `append+fsync` 0,92 ms'ydi. Yükselmenin sebebi ayrıca incelenmedi. Diğer ölçeklerde hibrit varyantın güncelleme süreleri de 0,9–3,6 ms arasında oynuyor.

**Okuma notları:**

- **Bellek:** Journal'ın çözülmüş durumu arşiv boyutunun ~3,3–4,7 katı kadar RSS tutuyor (50k'da 3,5 GB; isolate başına, yani arka plan isolate'i de kendi kopyasını tutar). Benchmark'ta üç depo örneği açık olduğundan tepe RSS 50k'da 11,6 GB oldu. Bu yüzden 100k journal koşulmadı.
- **Soğuk açılış ve ilk liste:** Journal'da kayıt sayısıyla doğrusal, 10k'da 1,6 sn. SQLite'ta meta veri listesi 10k'da 31 ms.
- **UI donması:** Journal'ın soğuk liste donması 10k'da 72 ms, 50k'da 484 ms. Büyük durum nesnesinin aktarımı ve `ArticleRecord` çözümü UI isolate'inde yapılıyor.
- **Bakım:** Journal'ın sıkıştırması tüm arşivi yeniden yazar (50k'da 16 sn, kilit altında). SQLite'ın WAL checkpoint'i 2–6 ms.
- **Tek yazım:** Kalıcı tek yazımda fark küçük; iki taraf da fsync maliyetine bağlı.
- **Ham fsync:** Aynı makinede bir saat içinde 0,88 ile 5,9 ms arasında değişti (p95 75 ms'ye kadar). **Evrensel bir fsync tabanı yoktur.**
- **UI etkisi:** `sqlite3` çağrıları çağıran isolate'te senkron çalışır. SQLite için UI donması ölçülmedi. Tablodaki SQLite süreleri, UI isolate'inde koşsalar o kadar bloklayacakları anlamına gelir. Liste (50k'da 147 ms) bir yardımcı isolate'e taşınmazsa UI'yi o kadar dondurur. Bu tablo bir hüküm değildir.

**Seçenekler ve kanıt durumu:**

| Seçenek | Ölçüldü mü | Not |
|---|---|---|
| 1. Mevcut snapshot + journal | Evet (1k–50k) | Yukarıda |
| 2. Journal + ayrı değişmez gövde deposu | **Hayır, inşa edilmedi** | En yakın ölçüm: ADR-001'in gövde ayırma prototipi (journal'sız, her yazımda index'i baştan yazar): 10k'da soğuk okuma 51 ms, güncelleme 57 ms ([storage-scaling/](benchmarks/storage-scaling/)). Journal'lı sürümün sayıları bilinmiyor |
| 3. İndeksli SQLite | Evet (1k–100k) | Yukarıda |
| 4. SQLite + Drift | **Hayır** | Drift aynı motor üzerinde kod üretimli bir katman; ek yükü ölçülmedi |
| 5. Hibrit (SQLite meta veri + dış gövde dosyaları) | Evet (1k–100k) | Yukarıda |

**Ölçülmeyenler:**

- İkili (binary) boyut. Bu ölçüm sistem `libsqlite3`'ünü kullandı; uygulamaya gömülü kütüphanenin APK'ya etkisi ölçülmedi.
- SQLite'ta eşzamanlı okuyucu/yazıcı davranışı ve isolate'ler arası paylaşım.
- Doğrudan GC duraklamaları. Yalnız UI isolate'inin en uzun durması ölçüldü.
- v3 journal'dan SQLite'a göç güvenliği.
- Cihazda ölçüm.

**UI liste modelleri:** Liste ekranı makaleleri Hive'daki `cachedItemsJson`'dan (`FeedItem`, içerik dahil) kuruyor. Gövdeleri liste modellerinden çıkarmak bu çalışmada yapılmadı.

## F. Gerçek kullanıcı performansı

**Ortam:** İzole AVD `dondurma-hardening`, Android 17, x86_64 emülatör, profile (AOT) derleme, Impeller (OpenGLES). Gerçek cihaz değil. Raster süreleri emülatörün yazılımsal çizicisinden gelir ve cihaz sayısı sayılmamalı. UI iş parçacığı (build) süreleri daha anlamlıdır. Tüm veriler sentetik; uygulama verisi yalnız bu AVD'de.

**Düzenekler** (ham veri: [benchmarks/phase3/android/](benchmarks/phase3/android/)):

- [`tool/device_smoke/frame_smoke.dart`](../../tool/device_smoke/frame_smoke.dart): uygulamanın kendi `main()`'ini 5 kaynak × 200 makale sentetik veriyle açar. Ölçülenler `FrameTiming` ile (zamanlayıcı yoklaması değil): ilk kare, ilk kullanılabilir liste, kaydırma, makale açma.
- [`tool/device_smoke/journal_smoke.dart`](../../tool/device_smoke/journal_smoke.dart): depolama, kontrol deneyleriyle birlikte.

### F.1 Android'deki 144–181 ms "depolama donmasının" kök nedeni

Önceki raporda Android'de göç (181 ms) ve sıkıştırma (144 ms) donmaları "nedeni bilinmiyor" diye geçmişti. Kontrol deneyleri (5 koşu):

| Ölçüm (UI isolate'in en uzun durması) | Sonuç |
|---|---|
| İlk kareden sonra **hiçbir iş yapmadan** ilk 500 ms | **161–224 ms** |
| Sonraki 500 ms'lik boş pencereler | 1. pencere 81–94 ms, sonrakiler 1,9–2,1 ms |
| Yardımcı isolate yalnız bellek ayırıyor (300 bin nesne) | 5,7–8,5 ms |
| Yardımcı isolate'te 11 MB JSON çözme + kodlama | 4,7–6,4 ms |
| Yardımcı isolate'te 11 MB yazma + fsync + rename | 3,6–5,2 ms |
| Göç, başlangıç penceresi bittikten sonra | **6,9–9,0 ms** |
| Göç, başlangıca denk gelince | 115–133 ms |
| Sıkıştırma ×5, başlangıçtan sonra | **1,5–9,3 ms** |

**Sonuç:** Donma depolamadan gelmiyordu. Süreç açılışının ilk ~1 sn'sinde bizim Dart kodumuz hiçbir şey yapmazken de 160–220 ms'lik bir durma oluyor. Önceki ölçümler bu pencereye denk gelmişti. Durmanın kaynağı (platform, motor ya da emülatör) belirlenmedi. GC, CPU işi ve dosya I/O'su kontrol deneyleriyle dışlandı.

### F.2 Soğuk açılış: büyüyen `feeds.hive` (bulundu ve düzeltildi)

**Bulgu:** Art arda soğuk açılışlarda süre her seferinde büyüyordu. `am start -W` ile ölçülen `TotalTime` 1.206 → 1.530 ms; liste kullanılabilir olana kadar geçen süre 694 → 1.019 ms (6 açılış).

**Kök neden:**

- Her yenileme geçişi, liste değişmemiş olsa bile tüm makale listesini (`cachedItemsJson`, bu veride 5,5 MB) Hive `feeds` kutusuna yeniden yazıyordu.
- Hive her `put`'u dosyanın sonuna ekler. Kutuyu ancak 60'tan fazla değer üzerine yazıldığında sıkıştırır. Soğuk açılış dosyanın tamamını okur.
- Ölçülen: açılış başına +5,5 MB; Hive sıkıştırmadan önce 61 MB. 61 MB'ta liste 1.111 ms'de, 5,5 MB'ta 522 ms'de kullanılabilir oldu.

**Çözüm:** `putListSnapshot` aynı anlık görüntüyü yeniden yazmaz. Hem ön plan hem arka plan yazıcısı bunu kullanır. Karşılaştırma isolate'in bellekteki Hive görüntüsüyle yapılır. `StorageOwner` bir süreçte aynı anda tek Hive yazarı olmasını sağladığı ve arka plan görevi kutuları her geçişte taze açtığı için bu görüntü diskle aynıdır. İstisna, sahiplik devrindeki bilinen yarış penceresidir (TH-026). Test: [`test/feed_snapshot_write_test.dart`](../../test/feed_snapshot_write_test.dart); denetim kaldırılınca kırmızıya dönüyor.

| | 6 açılışta `feeds.hive` | `TotalTime` | Liste kullanılabilir |
|---|---|---:|---:|
| Önce | +5,5 MB / açılış | 1.206 → 1.530 ms (sürekli artış) | 694 → 1.019 ms (sürekli artış) |
| Sonra | 11,08 MB'ta sabit (+158 B / açılış) | 1.116–1.161 ms | 576–920 ms (artış yok, ama geniş dağılım) |

Kök neden iddiasının kapsamı:
- Düzeltmeden sonra `TotalTime`'ın sabitlenmesi ve dosyanın büyümemesi ölçüldü.
- 61 MB ile 5,5 MB arasındaki liste süresi farkı (1.111 / 522 ms) **tek bir çift**.
- Düzeltmeden sonra liste süresi 576–920 ms arasında dağılıyor; bu dağılımın sebebi incelenmedi. Liste süresinin tamamı dosya boyutuna bağlanamaz.

Commit: `84c0b91`.

**Kalan risk:** Liste gerçekten değiştiğinde yazım yine dosya sonuna eklenir. Sık güncellenen bir kullanıcıda dosya, Hive'ın 60 değerlik eşiğine kadar anlık görüntü boyutunun katları kadar büyüyebilir. Önerilen düzeltme anlık görüntüyü Hive dışında, atomik değiştirilen tek bir dosyada tutmaktır. Bu bir format değişikliği olduğu için yapılmadı.

### F.3 Kare zamanlaması (3 koşu, emülatör)

| Senaryo | Kare | Build p50 / p99 / max | Bütçeyi (16,7 ms) aşan build | Raster p50 | Bütçeyi aşan raster |
|---|---:|---|---:|---:|---:|
| Açılış (ilk 2 sn) | 99–105 | 0,51–0,58 / 1,7–42,9 / 7,4–42,9 ms | 0–1 | 16,6 ms | 45–53 |
| Kaydırma (6 sn aşağı, 3 sn yukarı; liste 6.086 px — ekran 1.000 makalenin tamamını değil, sayfalanmış ilk kısmını gösteriyor) | 540–546 | 0,31–0,32 / 1,32–1,40 / 2,2–6,1 ms | **0** | 16,6 ms | 244–256 |
| Makale açma (2 sn) | 22–23 | 0,52–0,58 / 3,7–4,3 / 3,7–4,3 ms | 0 | 16,5 ms | 9–10 |

- **UI iş parçacığı:** Kaydırma ve makale açmada bütçeyi aşan tek build karesi yok. Açılışta en kötü tek kare 42,9 ms.
- **Raster:** Emülatörde yazılımsal çizici yüzünden medyan bütçe sınırında. Bu, cihazda kare düşürme olup olmadığı hakkında bilgi vermez. **"Sıfır kare düşmesi" iddia edilmez.**
- **Makale açma:** Push'tan sonraki ilk kare 18 ms.
- **İlk kullanılabilir liste:** Dart `main`'den sonra 650–828 ms. Koşu 2 tohumlama dahil; 3–4'te veri zaten vardı. Soğuk açılışlar F.2 tablosunda.
- **Kapsam:** "Bütçeyi aşan build yok" yalnız bu 6.086 px'lik kaydırma, bu sentetik veri ve emülatör içindir.

### F.4 Öncelik sırasına göre durum

| Öncelik | Durum |
|---|---|
| 1. Veri bütünlüğü | B ve A düzeltildi. READY değil (bağımsız doğrulama yok) |
| 2. Migration ve kurtarma | v2 göçü cihazda doğru (5/5), v2 boşaltıldı; disk alanı kontrolü; geçici dosya temizliği |
| 3. Sıkıştırma donması | Android'de depolamadan değil (F.1). Host'ta 7–9 ms. 10k'da kilit tutma ~2,8 sn (kalan risk) |
| 4. Arka plan kuyruk yakalama | 381 → 5 ms (host); cihazda 12,7 MB kuyruk 48–51 ms'de, donma 4,5–5,1 ms |
| 5. Soğuk açılış | Büyüyen `feeds.hive` bulundu ve düzeltildi (F.2) |
| 6–7. Kararlı ve tepe bellek | E bölümü |
| 8. Filtrenin ilk geçişi | Değişmedi: 10k makalede 15 ms, ~10 ms'si URL normalleştirme (MAX-PERFORMANCE) |
| 9. Makale açma | İlk kare 18 ms (emülatör) |
| 10. Kare akışı | UI iş parçacığında bütçe aşımı yok; raster emülatörde ölçülemez |

Kalan Android bulgusu: okuma yükü altındaki yazım testinde her koşuda bir yazım ~240 ms sürdü (hiçbiri başarısız olmadı). Bu, yardımcı isolate'teki ilk yazım; büyük olasılıkla o isolate'in arşivi soğuk yüklemesi. Ayrıca ölçülmedi.

## Kalan riskler (toplu)

- **READY değil:** Depolama mimarisi READY değil (bkz. durum özeti).
- **Bellek:** Journal arşivin tamamını isolate başına bellekte tutuyor; 10k'da ~0,76 GB, 50k'da ~3,5 GB. Ölçeklenen bir çözüm (E: SQLite veya hibrit) bir mimari karar gerektiriyor ve bu çalışmada seçilmedi.
- **Sıkıştırma kilidi:** 10k kayıtta ~2,8 sn, 50k'da ~16 sn sürüyor. Bu süre yazarların 2 sn'lik zaman aşımını aşıyor.
- **Hive dosyası:** Liste değiştikçe `feeds.hive` yine anlık görüntü boyutu kadar büyüyor; Hive ancak 60 değerden sonra sıkıştırıyor.
- **Native kod:** Windows/macOS'ta yeni native kod koşmadı. CI adımı hazır; koşması bir sonraki yetkili push'a bağlı.
- **Cihaz:** Gerçek Android/iOS cihaz ölçümü yok. Emülatör raster sayıları cihaz sayısı değil.
- **Belirsiz sonuç:** `unknown` sonuçlu bir yazım daha sonra görünür olabilir (tasarım gereği raporlanıyor).

## Commit'ler

| Commit | İçerik |
|---|---|
| `8dc563f` | B: okuyucu kilidi, `unknown` sonucu; A: `MembershipPass`, `clearCache` sonucu |
| `fdb5625` | C: kuyruk katlama; D: boş alan kontrolü, bekleme süresi, geçici dosya temizliği |
| `993961d` | B': yazar öncelikli kapı; paylaşılan katlama; sınırlı yeniden deneme; CI; doküman düzeltmeleri |
| `4057596` | Rapor taslağı |
| `84c0b91` | F: `feeds.hive` büyümesi; cihaz düzenekleri |
| `1719eac` | E ölçümleri, rapor tamamlandı |
| (son commit) | Danışman incelemesi: onaylanmamış frame testi, okuyucu gecikmesi ölçümü, sıkıştırma alan tahmini, Apple'da boş alan sorgusu yok, ifade düzeltmeleri |

Hiçbiri push edilmedi.

## Doğrulama

Bu sürümde test bütçesi/eşiği değiştirilen iki yer var (doğrulamalar gevşetilmedi):
- `settings_factory_reset_test`: bekleme döngüsünün üst sınırı 100 → 300 yineleme. HEAD'de 100'ün 98'i kullanılıyordu; okuyucu kilidi birkaç gerçek I/O turu ekledi. Döngü sonuç gelince erken çıkar, beklenen sonuç aynıdır.
- `journal_fold_test`: kapsam koruma eşikleri ölçülen dağılıma göre ayarlandı (geçerli > 2.000, bozuk > 2.000 dizi). Eşitlik doğrulaması değişmedi.

- `flutter analyze`: sorun yok.
- `flutter test`: 1235/1235 geçti (son tam koşu, `84c0b91` üzerinde).
- Yeni testler: `journal_visibility_test` (11), `journal_fold_test` (4), `journal_maintenance_test` (4), `membership_write_failure_test` (7), `feed_snapshot_write_test` (2).
