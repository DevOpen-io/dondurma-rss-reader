# Journal bütünlük raporu (Phase 4 A)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-002](ADR-002-journaled-archive.md) · [Doğruluk matrisi](FINAL-CORRECTNESS-MATRIX.md)

Kapsam: `lib/services/archive_journal.dart`, `lib/services/article_record_store.dart`, `lib/services/observed_article_persistence_io.dart`. Dal: `feat/technical-hardening`.

## A.3 Kurtarma kuralları (commit `f5c81c1`)

Önceki davranış: log'un sonunda checksum'ı tutmayan **tam** bir çerçeve, yırtık kuyruk gibi kesilip atılıyordu. Bu, onaylanmış bir yazımın sessizce kaybı demektir. Yeni kurallar:

| Durum | Sınıf | Davranış |
|---|---|---|
| Eksik son çerçeve (uzunluk başlığı dosyadan uzun) | Yırtık | Kesilir; onaylanmamış yazım |
| Hiç yazılmamış (tamamı sıfır) kuyruk | Yırtık | Kesilir |
| Tam çerçeve, checksum tutmuyor | Bozuk | **Kapalı başarısızlık**, dosyalar korunur |
| Hasarlı / desteklenmeyen başlık (yalnız `gen` dışında anahtar) | Bozuk | Kapalı başarısızlık |
| Log nesli ile snapshot nesli arasında 1'den büyük boşluk | Bozuk | Kapalı başarısızlık |
| Log çerçeve içeriyor ama snapshot yok | Bozuk | Kapalı başarısızlık |
| Log nesli = snapshot nesli − 1 (yarıda kalmış sıkıştırma) | Eski log | Eski log atılır, snapshot geçerli |
| Kesintiye uğramış v2 → v3 göçü | Göç | v3 bütün olarak (rename ile) yayınlandıktan sonra v2 arşivi boşaltılır (dosya kalır, içeriği boş arşiv olur). Önce dizin fsync'lenir |

`wipeAll` artık önce `replaceLog(journalHeader(generation))` yapıyor. Bu sayede sıfırlama ortasında kesilen bir süreç eski log'u yeni snapshot'la birlikte okumaz.

Bozuk bir journal **otomatik olarak silinmez**. Okumalar boş döner, yazımlar `failed` döner, GC listesi "temiz değil" der ve dosyalar bayt bayt korunur (test: `expectFailsClosed`). Yalnız kullanıcının açık eylemi olan fabrika ayarına dönüş arşivi temizler (test: "a factory reset clears an archive that failed closed").

### Testler

- `test/journal_recovery_test.dart`: 9 test. Her satır için ayrı test; `_CutPublish` ile yayın ortasında kesme dahil. **20/20 tekrar geçti.**
- `test/article_archive_journal_test.dart`: checksum testi "kesip devam et"ten "kapalı başarısızlık"a çevrildi (davranış değişikliği, zayıflatma değil).
- Gerçek süreç öldürme (`tool/crash/run_kill_loop.sh`): 20 tur SIGKILL. Yazar her onaylanan yazımı bir dosyaya bildirir; doğrulayıcı yeniden açar ve her onaylananı arar. **20/20 tur, 5.488 onaylı yazım, kayıp 0** (`f5c81c1`, [ham veri](benchmarks/phase4/kill_loop_20_rounds.txt)). Okur/yazar kilidi `e908ac3`'te değiştiği için son kodda yeniden koşuldu: **20/20 tur, 5.989 onay, kayıp 0** (`26d4cc9`, [ham veri](benchmarks/phase4/kill_loop_20_rounds_26d4cc9.txt)).

## A.1 Okur/yazar adilliği

Önceki sorun: art arda gelen yazarlar, aynı süreçteki bir okuru süresiz bekletebiliyordu.

Mekanizma (paylaşılan okur flock'u + `.flock.gate` yazar öncelik kapısı):

1. Sıcak okur, en fazla 100 ms bayat veriyi kabul eder. Daha bayatsa yetişmek için en fazla 50 ms bekler.
2. Paylaşılan kilidi 20 ms içinde alamayan okur, kapıyı yazar gibi **özel** olarak ister. Böylece yazar akışı onu geçemez.
3. Aynı isolate'te kuyrukta bekleyen yazar bir olay döngüsü turu verir.
4. **Yeni (`e908ac3`):** Aynı isolate'te bekleyen bir okur varsa, kuyruktaki yazar onun içeri girmesini en fazla 50 ms bekler.

Madde 4, Windows CI'da görülen bir başarısızlıktan sonra eklendi: "a stream of writers does not starve a reader" testinde bayat okur 600 yazım sırasında yetişemedi. **Sebep doğrulanmadı.** Hipotez: Windows'un ~15 ms zamanlayıcı çözünürlüğünde okurun 2 ms'lik yoklaması iki yazım arasındaki anı kaçırıyor. Madde 4'ün işe yaradığına dair önce-başarısız kanıtı yok: test yerelde bu değişiklikten önce de 10/10 geçiyordu. Sonrasında Desktop CI `48675736226` ve `48677044668` (Windows, macOS, Linux) yeşil.

### Kanıt gücü (mutasyon)

| Mutasyon | Adillik testi başarısız / 10 |
|---|---|
| Bayatlık beklemesi kaldırıldı | 8/10 |
| Kuyruk devri turu kaldırıldı | 2/10 |

Test olasılıksaldır: ikinci mutasyonu zayıf yakalar. Eşikler gevşetilmedi. Düzeltilmiş kod yerelde **20/20** geçti; Windows'ta CI koşusu yeşil.

**Bilinen kararsızlık, sebebi bulunamadı:** Madde 4'ten sonra da Linux CI'da tam suite içinde (`26d4cc9`, koşu `48676860468`) aynı imzayla bir kez başarısız oldu (`Actual: <2>`).

Yerelde üretilemedi:

| Koşul | Sonuç |
|---|---|
| Tek çekirdek (`taskset -c 0`) | 20/20 |
| 20 meşgul döngüyle CPU yükü | 20/20 |
| Geçici dizin gerçek diskte | 20/20 |
| Disk + sürekli `dd conv=fsync` + CPU yükü | 20/20 |
| Tam suite 2 çekirdekte (`taskset -c 0,1`) | 3/3 (bu koşularda başka, önceden var olan iki zamanlama testi düştü: [PHASE4-FINAL-REPORT.md](PHASE4-FINAL-REPORT.md) § 32–34) |

Olası açıklama (doğrulanmadı): bayat okur tasarım gereği en fazla 50 ms bekler, sonra bayat görünümü döndürür. Garanti "okur süresiz beklemez"dir; "50 ms içinde mutlaka yetişir" değil. Yüklü bir runner'da yazarın kilit altındaki işi bu bütçeyi aşarsa test başarısız olur.

Teste teşhis mesajı eklendi (yazım sayıları); eşik gevşetilmedi, test atlanmadı. **A.1 bu yüzden "yük altında doğrulanmadı" olarak raporlanıyor.**

## A.2 Bilinmeyen yazım sonuçları

Bir ekleme başarısız olup geri alması da başarısız olursa sonuç `StoreWriteResult.unknown` olur. `retryable` hem `failed` hem `unknown` için doğrudur. Çağıranlar:

| Çağıran | `unknown` durumunda | Başarı sayılıyor mu |
|---|---|---|
| `BookmarkProvider` kayıtlı yer imlerini arşive geri kazandırma | Bir kez yeniden dener (claim hâlâ canlıysa); başarısızlıkta Hive'daki yer imi kopyası korunur | Hayır; yalnız `applied` |
| `BookmarkProvider` yer imi ekleme (gecikmeli kayıt) | Bir kez yeniden dener (claim hâlâ canlıysa) | Hayır |
| `BookmarkProvider` yer imi sahipliği kaldırma | En fazla 2 deneme; `rejected` (sıfırlama çiti) denemeyi bitirir | Hayır |
| `BookmarkProvider.restoreBookmarks` (yedekten içe aktarma) | Yeniden denemez; kalıcı kayıt eksik kalabilir (**bilinen sınır**, düzeltilmedi) | Hayır |
| `TempCacheMembership` kayıt / şerit | Yeniden deneme listesine alınır, aynı turda tek tekrar; yine olmazsa "unsettled" raporlanır (ilk kalıcı hatadan sonra kalanlar denenmeden) | Hayır |
| `ArticleCleanupService` (sahiplik eşitleme, tombstone) | Tur `failed` işaretlenir | Hayır |

Test: `test/membership_write_failure_test.dart` → "an unknown outcome is retried, never taken as success".

## Kalan sınırlar

- Windows ve macOS'ta native kilit ve adillik yalnız CI'da koştu; fiziksel makinede denenmedi.
- Workmanager isolate'inde (Android arka plan) gerçek cihazda çok-isolate yarışı denenmedi.
- Bozuk journal için kullanıcıya özel bir kurtarma ekranı yok: arşiv "kullanılamaz" olarak kalır, uygulama geri kalanıyla çalışır.
