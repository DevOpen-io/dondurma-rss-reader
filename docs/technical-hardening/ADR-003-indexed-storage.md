# ADR-003: Makale arşivi için dizinli depolama (SQLite)

[Teknik sağlamlaştırma dizini](README.md) · [ADR-002](ADR-002-journaled-archive.md) · [Karşılaştırma](INDEXED-STORAGE-COMPARISON.md) · [Göç doğrulaması](STORAGE-MIGRATION-VERIFICATION.md)

- **Durum:** Önerildi. Aday `feat/indexed-storage` dalında uygulandı. **Üretimde etkin değil:** yalnız `--dart-define=DONDURMA_INDEXED_STORAGE=true` ile derlenen sürüm seçer. Merge ve etkinleştirme kararı sahibine aittir.
- **Tarih:** 2026-12-11
- **Kapsam:** Yalnız `ArticleRecordStore`'un kalıcı arşivi. Hive ayarları, abonelikler, okundu işaretleri, liste anlık görüntüsü ve medya havuzu taşınmadı.

## Bağlam

ADR-002'nin journal'ı tek yazımı fsync tabanına indirdi (~1 ms). Ama:

- Arşivin tamamını isolate başına bellekte tutuyor: 50k'da ilk sayfadan sonra +3,5 GB.
- Açılış kayıt sayısıyla doğrusal büyüyor: 10k'da ilk liste 1,6 sn, 50k'da 8,3 sn.
- Bakımı (sıkıştırma) arşivi kilit altında baştan yazıyor: 10k'da ~2,8 sn, 50k'da ~16 sn.

Phase 3 incelemesi ayrıca kilitsiz okumada bir veri kaybı hatası buldu. Okuma ve yazma tutarlılığını kendimiz garanti etmek, kendi kilit protokolümüz demek.

## Değerlendirilen adaylar

Ölçümler: [INDEXED-STORAGE-COMPARISON.md](INDEXED-STORAGE-COMPARISON.md). Hepsi aynı veri, aynı işlemler, aynı dayanıklılık.

| Aday | Artısı | Eksisi |
|---|---|---|
| A. Sertleştirilmiş journal | Bağımlılık yok, yazım ~1 ms | Bellek ve açılış doğrusal; sıkıştırma kilidi saniyeler; kendi kilit ve kurtarma protokolü |
| B. Journal + ayrı gövde dosyaları | Gövdeler bellekten çıkar (50k: +192 MB) | Meta veri yine tamamen yüklenir (50k ilk sayfa 600 ms); gövde yazımı iki kaynak ve 2,5× yavaş; journal'ın bütün karmaşıklığı kalır |
| C. Doğrudan SQLite (`sqlite3`) | İlk sayfa 100k'da 5 ms; bellek ~sabit; WAL ile okuyucu/yazıcı tutarlılığı motorun garantisi; tek bağımlılık | Uygulama SQL ve şemayı kendisi yönetir; ikili boyut artar |
| D. SQLite + Drift | Tipli sorgular, şema göçü araçları, hazır arka plan isolate'i | Aynı isolate'te C'ye yakın (+4 ms ilk sayfa), arka planda her çağrı bir tur (toplu yazım ×2,5); prototip için 61 paket, `build_runner` adımı, iki tablo için 1.172 üretilmiş satır |
| E. SQLite meta veri + dış gövde dosyaları | Tam materyalizasyon ve gövde okuma daha hızlı | Gövde yazımı iki kaynak ve 2,5× yavaş; dosya ile veritabanı arası çökme tutarlılığı ek kurtarma kuralı ister. Uygulama hiçbir yerde tam materyalizasyon yapmıyor |

## Karar

**C: doğrudan SQLite**, gövdeler ayrı bir tabloda (`bodies`), meta veri `records`'ta.

Gerekçe:

1. **Ölçülen fark büyük ve kullanıcıya dönük.** Açılış/ilk liste 1,6 sn (10k) → 5 ms. 50k'da bellek +3,5 GB → ~0. Tek yazım değişmiyor (fsync'e bağlı, ~1 ms).
2. **Tutarlılık motordan gelir.** WAL'da okuyucular yalnız commit'lenmiş veriyi görür ve yazıcıyı engellemez. Yazıcılar dosya kilidiyle (`BEGIN IMMEDIATE` + `busy_timeout`) sıralanır. Bunlar Phase 3'te kendi kodumuzla kurduğumuz garantiler; burada SQLite'ın test edilmiş motoruna geçiyor.
3. **Drift'e göre:** Performans aynı sınıfta. Şemamız iki ana tablo ve az sayıda sorgu. Drift'in kod üretimi ve bağımlılık ağacı bu ölçekte getirisinden fazla bakım yükü. İlerde sorgu sayısı büyürse yeniden değerlendirilir; şema Drift'e geçmeye engel değildir.
4. **E'ye göre:** Gövdeleri dosyada tutmanın kazancı tam materyalizasyonda, ki uygulama bunu yapmıyor. Bedeli her gövde yazımında ikinci bir kaynak ve çökme kuralı.

## Uygulama (adayın şekli)

- **[`lib/services/indexed_archive.dart`](../../lib/services/indexed_archive.dart):** Arşiv başına tek, uzun ömürlü çalışan isolate bağlantının sahibi. Her ifade ve her commit fsync'i orada çalışır. Sınırlı istek kuyruğu var (geri basınçla); etkileşimli istekler bakımın önünde.
- **[`lib/services/indexed_archive_api.dart`](../../lib/services/indexed_archive_api.dart):** Saf Dart arayüz. Depo web'de derlenmeye devam eder; web'de dizinli arşiv yoktur.
- **İki aşamalı yazım:**
  - Çalışan `BEGIN IMMEDIATE` açar ve yalnız planın okuduğu satırları döndürür.
  - Mevcut mutasyon planları (epoch çitleri, generation'lar, canlı çağıran durumunu okuyan `claimCheck`) çağıranda **değişmeden** çalışır.
  - Delta çalışanda commit edilir. Başarısız COMMIT `unknown` döner.
  - Arşiv başına bir işlem kapısı vardır; unutulan işlem zaman aşımıyla geri alınır.
- **Listeler:** Yalnız meta veri döner (`listRecordsForGc` gövdesi olan kayıtları ayrıca bildirir). Gövdeye ihtiyaç duyan üç çağıran gövdeyi tek tek okur.

### Şema (sürüm 1, `PRAGMA user_version`)

```sql
meta(k TEXT PRIMARY KEY, v TEXT) WITHOUT ROWID            -- epoch, activated
records(key TEXT PRIMARY KEY, feed_url, id, generation, tombstoned,
        published_at, has_body, meta TEXT) WITHOUT ROWID  -- meta: kaydın JSON'u, gövdesiz
  INDEX records_feed(feed_url), records_published(published_at DESC)
bodies(key TEXT PRIMARY KEY REFERENCES records ON DELETE CASCADE, body TEXT)
seen(key TEXT PRIMARY KEY, at TEXT) WITHOUT ROWID
quarantine(key TEXT PRIMARY KEY, record TEXT) WITHOUT ROWID
```

Kimlik, journal'daki ile aynı `ArticleRef.key`'dir (`[feedUrl, id]` JSON'u): kaynağa özgü GUID'ler, tombstone'lar, generation'lar, epoch, yeniden deneme durumu ve medya manifesti olduğu gibi korunur. Kayıt alanları tek tek sütunlara bölünmedi. Sorgulanan alanlar sütun, gerisi JSON. Sahiplik sorgusu için ayrı sütun veya indeks henüz yok.

### Dayanıklılık ayarları

| Ayar | Değer | Neden |
|---|---|---|
| `journal_mode` | WAL | Okuyucular yazıcıyı engellemez ve yalnız commit'li veriyi görür. WAL açılamazsa arşiv açılmaz (fail closed) |
| `synchronous` | FULL | WAL her commit'te fsync'lenir; onaylanan yazım elektrik kesintisinde kalır. NORMAL bunu garanti etmez; kullanılmadı |
| `busy_timeout` | 2 sn | Arşivin mevcut kilit zaman aşımı sözleşmesi (`failed`) |
| `foreign_keys` | ON | Gövde, kaydı silinince gider |
| Checkpoint | SQLite'ın otomatik checkpoint'i (1.000 sayfa) + sıfırlamada `TRUNCATE` | Ölçülen checkpoint 2–6 ms |
| Bütünlük | Göçte `integrity_check`; `check()` ile `quick_check` | |
| Sıfırlama | Tek işlemde silme + `VACUUM` (silinen satırlar boş sayfalarda kalmasın) + yarım göç dosyalarının silinmesi | |

### Kaynaklar arası tutarlılık

SQLite işlemi yalnız veritabanını kapsar. Hive kutuları ve medya dosyaları bunun dışında. Mevcut kurallar değişmedi:

- Medya dosyası önce yazılır; manifest sonra commit edilir. Yetim dosyayı temizlik siler.
- Yaşam döngüsü çitleri (epoch, generation, tombstone) işlemin içinde, planla aynı anda kontrol edilir.

### Bağımlılık ve ikili boyut

- **Bağımlılık:** `sqlite3` 3.9.3. `pubspec.lock`'a başka değişiklik girmedi.
- **İkili:** Paketin derleme kancası hazır SQLite ikilisini indirir ve paket içinde sabitlenmiş SHA-256 özetiyle doğrular. Linux x64 `libsqlite3.so` 1,82 MB.
- **APK etkisi:** arm64 profile APK'da +1,73 MB `libsqlite3.so`. Bayrak kapalıyken Dart kodu ağaçtan atılıyor (`libapp.so` aynı boyutta). APK dosya boyutu farkı 5,15 MB; bunun 3,4 MB'ı içerikle açıklanamadı, incelenmedi. Ham: [apk_size_arm64_profile.txt](benchmarks/phase4/android/apk_size_arm64_profile.txt).
  - **Phase 5 güncellemesi:** "bayrak kapalıyken Dart kodu ağaçtan atılıyor" artık geçerli değil. Arka uç diskten seçildiği için ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md)) indexed kod her derlemede bulunur.
  - Release arm64 karşılaştırmasında (hardening'e göre) fark 1.938.713 bayt: `libsqlite3.so` 1.731.512 + `libapp.so` 196.608 + ~10 KB zip meta verisi. Fark tamamen açıklanıyor. Phase 4'teki açıklanamayan kısım profil derlemesine aitti ([PHASE5-FINAL-REPORT.md](PHASE5-FINAL-REPORT.md) §18).
- **Apple:** SQLite ikilisinin gizlilik bildirimi gereksinimi [APPLE-PRIVACY-AUDIT.md](APPLE-PRIVACY-AUDIT.md) içinde.

## Gelecekte arama (Phase 4 I, yalnız değerlendirme)

Uygulamanın araması değişmedi: başlık, açıklama ve site adında, bellekte, büyük/küçük harf duyarsız alt dize. Ölçüm: [`tool/benchmarks/phase4_fts5_eval_test.dart`](../../tool/benchmarks/phase4_fts5_eval_test.dart), ham veri [benchmarks/phase4/fts5/](benchmarks/phase4/fts5/). Host JIT; TR/ES/EN sentetik veri.

| Motor | Mevcut aramayla aynı sonuç (16 sorgu) |
|---|---|
| `LIKE '%q%'` | Hayır: SQLite yalnız ASCII harfleri katlar (`ŞİRKET`, `ECONOMÍA`, `istanbul` farklı) |
| FTS5 `trigram` | Hayır: Türkçe noktalı `İ` katlanmıyor |
| FTS5 `unicode61` (kelime) | Hayır: kelime araması, alt dize değil |
| FTS5 `trigram case_sensitive 1`, metin ve sorgu Dart'ta küçük harfe çevrilmiş | **Evet**, karşılaştırılabilen 15/15 sorguda; 2 karakterli sorgu trigram'ın altında, tarama gerekir |

100k kayıtta meta arama: Dart taraması 139 ms, katlanmış trigram 7,7 ms. Gövde trigram indeksi 100k'da 404 MB (veritabanının ~%94'ü kadar); üç meta indeksi (iki trigram, bir kelime) toplam 193 MB. Tek güncelleme indeksli 1,2 ms, indekssiz 0,9 ms (diskte, fsync'li).

Sonuç: İleride arama SQLite'a taşınırsa şema v2'ye **ek** bir sanal tablo (`records`'tan türetilen, katlanmış metin) yeter; mevcut tablolar değişmez, ikinci bir tam göç gerekmez. Gövde araması indeks boyutu yüzünden ayrıca karar ister. Bu fazda hiçbir arama özelliği eklenmedi.

## Göç ve geri dönüş

Ayrıntılar: [STORAGE-MIGRATION-VERIFICATION.md](STORAGE-MIGRATION-VERIFICATION.md).

- **Göç:**
  - v1/v2 önce journal'ın mevcut göçüyle v3'e geçer.
  - v3 akıtılarak (sınırlı bellekle) ayrı bir veritabanına kopyalanır.
  - Her kayıt, damga, karantina kaydı ve epoch kaynakla karşılaştırılır.
  - Atomik yeniden adlandırmayla etkinleşir. Kaynak ancak bundan sonra silinir.
- **Geri dönüş (eski sürüme):** Kayıpsız değildir. Etkinleştirmeden sonra kaynak silinir; eski bir sürüm boş arşiv görür. Eski kopyayı saklamak, kullanıcının sildiği içeriği gizli bir kopyada tutmak demek olurdu. Bunun yerine dışa aktarma da uygulanmadı.

## Sonuçlar

- Bellek ve açılış artık arşiv boyutuyla büyümüyor (ölçülen 100k'ya kadar).
- Sıkıştırma ve uzun kilit yok. Bakım, SQLite'ın checkpoint'i (ms).
- Yeni riskler:
  - Yerel bir kütüphane: platform derlemeleri, Apple bildirimi, ikili boyut.
  - Bizim yazdığımız göç kodu.
  - Kayıt JSON'unun bir sütunda tutulması: şema değişikliği yine göç ister.
- Eksik ölçümler: telefon üzerinde, release AOT'de ve Android PSS ile ölçülmedi.
