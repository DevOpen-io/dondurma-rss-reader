# Regex doğruluk raporu (Phase 4 C)

[Teknik sağlamlaştırma dizini](README.md) · [Doğruluk matrisi](FINAL-CORRECTNESS-MATRIX.md) · Ham veri: [regex_worker_vs_sync.json](benchmarks/phase4/regex_worker_vs_sync.json)

Kapsam: `lib/services/bounded_regex_matcher.dart`, `lib/services/feed_list_filter.dart`. Commit `f92ee6e`. Dal: `feat/technical-hardening`.

## C.1 Karar kimliği

Önce: önbellek anahtarı metnin uzunluğu ve hash'iydi. Aynı uzunluk ve hash'e sahip iki farklı metin aynı kararı paylaşabilirdi.

Şimdi anahtar tam kayıttır: `(pattern, title, description?)`. Hash yalnız tablo dağılımı içindir, eşitlik tam metinle kontrol edilir.

Test: "texts with equal length and hash never share a verdict". Aynı uzunluk ve `hashCode`'a sahip iki farklı metin üretilir. Eski anahtar ikincisine önbellekten `true` döndürüyordu; şimdi ikincisi ayrıca eşleştirilir ve `false` alır.

## C.2 Tam yerleşim (settle)

Önce: bekleyen (worker'dan henüz dönmemiş) kararlar varken liste geçici sonuçla çiziliyor ve bu geçici sonuç kalıcı kararlarda kullanılabiliyordu.

Şimdi:

- `request()` her kural/metin için bir `Future` döndürür. `KeywordExcluder.settle` istek kapsamlıdır (`VerdictKey`) ve listedeki **her** karar gelene kadar tamamlanmaz.
- Worker yanıt veremezse karar `MatchUnavailable` olur. Bu "eşleşmedi" sayılmaz; kural uygulanamadı olarak raporlanır.
- Önbellekten düşen kararlar yerleşim sırasında yine karar verir (test: "verdicts evicted from the cache during settlement still decide").
- Bekleyen bir "yalnız göster" kuralı genel kuralları dışarıda bırakmaz.

## C.3 Sınırlı kaynak

| Sınır | Değer |
|---|---|
| Kuyruktaki eşleşme | 20.000. Doluyken `verdict` kuyruğa eklemez (liste sonraki turda yeniden sorar), `request` yer açılmasını bekler |
| Tek toplu iş | 256 |
| Önbellek | LRU |
| Derlenmiş desen | 256 |

## C.4 Worker güvenilirliği

| Durum | Davranış | Test |
|---|---|---|
| Worker başlayamıyor | İstekler açıkça hata verir | "a worker that cannot start fails requests explicitly" |
| Worker başlangıçta hiç yanıt vermiyor | Zaman aşımı | "a worker that never answers its start times out" |
| Bir desen worker'ı öldürüyor | O desen `broken` işaretlenir, diğerleri çalışmaya devam eder; kullanıcıya "geçersiz" durumu gösterilir | "a pattern that kills the worker is marked broken…" |
| Başlarken dispose | Geride worker kalmaz | "disposal while the worker starts leaves no worker behind" |
| Dispose sonrası yerleşim | Başarısız olur, karar verilmez | "a disposed matcher fails settlement…" |

Toplu işler kimlikle eşleşir: geç gelen bir yanıt başka bir işin sonucu sanılmaz.

## C.5 Hangi kural worker'a gider

`_needsBudget` (muhafazakâr): şunlardan biri varsa kural worker'da, zaman bütçesiyle çalışır:

- `*` veya `+`
- `{n,}`
- grup üzerinde `{n}`
- geri referans

Diğer düz kurallar UI isolate'inde senkron çalışır. Kullanıcının hiçbir geçerli kuralı sessizce devre dışı bırakılmaz.

### Bedeli (host JIT, 10.000 makale, 1.000 eşleşme)

| Dil | Kural | Senkron UI donması | Worker yerleşim süresi | Worker ile UI donması |
|---|---|---:|---:|---:|
| TR | `/(fırsat)+ haberi/` | 131,1 ms | 227,2 ms | 10,9 ms |
| ES | `/ofertas? de \w+/` | 15,7 ms | 117,1 ms | 11,4 ms |
| EN | `/^\d+ (deals\|offers)$/` | 2,8 ms | 172,3 ms | 16,0 ms |

Okuma:

- Felaket geri izleme riski olan kurallarda UI donması 131 ms'den 11 ms'ye iner.
- Basit kurallarda worker daha pahalı: EN satırında senkron 2,8 ms, worker ile 16 ms UI donması. Bunun sebebi `_needsBudget`'ın `+` gördüğü her kuralı worker'a göndermesidir (muhafazakâr seçim).
- Toplam sonuç süresi worker ile daha uzun (117–227 ms); liste bu sürede eski kararla değil, yerleşim tamamlanınca güncellenir.

## Testler

- `test/regex_correctness_test.dart`: 11 test. **20/20 tekrar geçti.**
- `test/keyword_rules_test.dart`: politika testleri yeni kurala göre güncellendi.

## Kalan sınırlar

- Ölçümler host JIT'tir; Android'de worker başlatma maliyeti ölçülmedi.
- `_needsBudget` sözdizimsel bir sezgidir: güvenli olduğu hâlde worker'a giden kurallar var (EN örneği). Daha ince bir analiz yapılmadı.
