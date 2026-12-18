# D-4, D-5 ve D-3 düzeltme raporu

Tarih: 2026-12-17. Görev: [FINAL-ACCEPTANCE-TASK.md](FINAL-ACCEPTANCE-TASK.md). Kanıtlar repo dışında, `~/dondurma-acceptance/final-acceptance/` altında (`d4/`, `d5/`, `android/`).

| | commit | dal |
|---|---|---|
| D-4 | `1139253` | `feat/technical-hardening` (indexed'e `2946894` ile merge) |
| D-5 | `3797a82` | aynı |
| D-3 | `03c75ff` | aynı |

## D-4: Türkçe noktalı ve noktasız I

### Kök neden (kanıtlandı)

Düz anahtar kelime kurallarında (`/regex/` olmayanlar) üç ayrı yerde sorun vardı:

1. **Büyük-küçük harf eşleşmesi.** `RegExp(caseSensitive: false, unicode: true)`, ECMAScript'in basit Unicode case folding'ini kullanır. Bu kuralda `İ` (U+0130) ve `ı` (U+0131) hiçbir harfle eşleşmez:
   - `i` yalnız `i` ve `I` ile eşleşir.
   - `İ` yalnız kendisiyle eşleşir.
   - `ı` yalnız kendisiyle eşleşir.

   Dart VM'de bir betikle doğrulandı.
2. **Kural küçültülüyordu.** Kural `toLowerCase()` ile küçültülüyordu:
   - Dart VM'de `'İ'.toLowerCase()` sonucu `i` olur. `İstanbul` kuralı `istanbul`a dönüşüyor ve metindeki `İ` ile eşleşmiyordu.
   - Web'de (JS) aynı çağrı `i` + U+0307 verir, yani bir harf daha eklenir.
3. **ASCII hızlı tarayıcı.** ASCII olmayan birimlerden yalnız KELVIN SIGN ve uzun s'yi tanıyordu. `İ` ve `ı` hiçbir zaman eşleşmiyordu.

### Politika (uygulamadan önce tanımlandı)

Düz kurallarda dört I harfi şöyle eşleşir:

| kuraldaki harf | metinde eşleştiği harfler | neden |
|---|---|---|
| `i`, `İ` (noktalı) | `i`, `İ`, `I` | Türkçe büyük `İ`, İngilizce büyük `I` |
| `ı` (noktasız) | `ı`, `I` | Türkçe büyük `I` |
| `I` | `i`, `İ`, `ı`, `I` | `I` belirsizdir: İngilizcede `i`'nin, Türkçede `ı`'nın büyüğü |

- Bağıntı simetriktir. `ı` hiçbir zaman `i` ile eşleşmez: `sınır` ve `sinir` ayrı kalır.
- Yalnız büyük harfle yazılmış bir kural (`SINIR`) iki kelimeyi de yakalar. Bu, büyük `I`'nın gerçek belirsizliğidir.
- Diğer bütün karakterler motorun kendi folding'iyle eşleşir. İngilizce ve İspanyolca davranış değişmez (aşağıdaki koruma testine bakın).
- Kelime sınırları (`\p{L}\p{N}_`) değişmedi. Yalnız-başlık (`title:`), genel, feed'e özel, hariç tutma ve "yalnız göster" kuralları aynı kural nesnesini kullanır, hepsi politikayı alır.
- **`/regex/` kuralları değişmedi.** Motorun folding'iyle çalışırlar. `/istanbul/`, `İSTANBUL`'u eşleştirmez. Kullanıcı ikisini de istiyorsa `/[iİ]stanbul/` yazmalıdır. Regex'in anlamı sessizce değiştirilmedi.

Kapsam dışı (bilinçli):
- Metinde ayrışık `i` + U+0307 biçimi.
- Metinde U+E000 karakteri. Noktasız kurallarda iç işaret olarak kullanılır, gerçek bir U+E000 `I` gibi okunur.
- Arama alanı (`feed_list_filter.dart` 49-54). Hâlâ `toLowerCase()` ile eşleşir, `istanbul` araması `İSTANBUL`'u bulmaz. Bu ayrı bir bulgudur, D-4 kapsamında değildir.

### Düzeltme

`lib/services/feed_list_filter.dart`:

- **ASCII tarayıcı.** Hızlı yol korundu. Kural kelimesinde `I` büyük harf olarak saklanır.
  - Tarayıcı metindeki `İ`'yi `i` ile başlayan kelimeler için başlangıç kabul eder.
  - Metindeki `ı`'yı yalnız `I` ile başlayan kelimeler için başlangıç kabul eder.
  - Uyuşmazlık yolunda iki ek tamsayı karşılaştırması yapılır.
- **ASCII olmayan kurallar.** I harfleri sınıf olarak yazılır (`[iİ]`, `[iİı]`).
  - Metinde `İ`/`ı` yoksa düz kelime regex'i kullanılır. Bu durumda sonuç aynıdır ve düz regex daha hızlıdır.
- **Noktasız kurallar** (`ı` içerenler). Önce metnin kendisi üzerinde gevşek bir üst-küme regex'i denenir. Yalnız o eşleşirse metindeki `I` bir işaretle değiştirilip asıl regex çalıştırılır. Bunun nedeni, büyük-küçük harfe duyarsız bir regex'in `I` ile `i`'yi ayıramamasıdır.

### Testler (önce başarısız, sonra geçen)

`7f3148f` üzerinde çıktı: `d4/before-7f3148f-keyword_rules_test.txt`. 3 test başarısızdı.

- `keyword_rules_test.dart`: politika tablosu (20 eşleşen ve 11 eşleşmeyen çift, başlıkta ve gövdede), `title:`, hızlı yolun korunması, regex anlamı, genel, feed'e özel ve "yalnız göster".
- `keyword_scan_equivalence_test.dart`:
  - Referans regex politikaya göre güncellendi. Her kod noktası için yapılan folding kanıtı korundu.
  - Yeni: `İ`/`ı` içermeyen kural ve metinlerde 200.000 rastgele metinle eski davranışla aynı sonuç. Bu, EN/ES korumasıdır.
  - Yeni: ASCII olmayan I kuralları için 200.000 metin.
  - Yeni: noktasız kurallar için regex kullanmayan, harf harf bir referansla 100.000 metin.

### Benchmark

`tool/benchmarks/keyword_literal_bench_test.dart`:
- Dil başına 10.000 makale ve 5–6 kural.
- Aynı iş yükü, önce ve sonra 5 kez sırayla koşuldu. Her koşu 7 geçişin medyanıdır.
- Kaynak: `d4/ab5/`. `bench-before-*`, `bench-after-*` ve `ab`–`ab4` ara kod ve iş yükü sürümleridir, geçersizdir.

| iş yükü | önce (µs) | sonra (µs) | fark | eşleşen |
|---|---|---|---|---|
| EN | 12.911 | 13.080 | +%1,3 | 1000 → 1000 |
| ES | 39.281 | 39.647 | +%0,9 | 1000 → 1000 |
| TR (eşleşen) | 30.881 | 27.836 | −%9,9 | **0 → 9999** (hata düzeldi, iş yükü eşdeğer değil) |
| TR (hiç eşleşmeyen) | 54.590 | 72.320 | +%32,5 | 0 → 0 |

- TR-miss maliyeti mutlak olarak 10.000 makalede +17,7 ms'dir, yani makale başına 6 kural için yaklaşık 1,8 µs.
- Kaynağı noktasız (`ılgaz`) kuralın ön süzgeci ve Türkçe metinde ASCII tarama kurallarının ek karşılaştırmalarıdır.
- Kural başına ölçüm (JIT, `flutter test`): `ılgaz` 16,2 → 21,4 ms, `reklam` 12,9 → 15,0 ms, `İSKELE` 13,6 → 10,1 ms.
- AOT (release) ölçümü yapılmadı.

### Cihaz doğrulaması (SQLite `7fbb61a` APK)

- Kurallar `istanbul` ve `IĞDIR` gerçek seçiciyle yedekten yüklendi.
- Haber kategorisinde "İSTANBUL trafiği yoğun" ve "Iğdır ılık hava" gizlendi, diğer 13 öğe göründü.
- Yeniden başlatmadan sonra da gizli kaldılar.
- Journal APK'sında D-4 ayrıca denenmedi. Kod iki dalda aynıdır.
- Linux release'te aynı iki öğe gizlendi.

## D-5: Android BACK

### Kök neden

Ana ekranın `PopScope`'u geri tuşunu yalnız çekmece açıkken talep ediyordu (`canPop: !_drawerOpen`). Arama açıkken Android predictive back'i sisteme bırakıyordu ve sistem uygulamayı kapatıyordu.

### Düzeltme (`lib/screens/home_screen.dart`)

- `canPop`, akış sekmesinde arama açıkken de `false` olur.
- Sıra şöyledir:
  1. Çekmece kapanır.
  2. Arama kapanır. Kapat düğmesiyle aynı `_closeSearch()` çağrılır: sorgu geçmişe yazılır, liste tüm makalelere döner.
  3. En son uygulamadan çıkılır.
- Klavye ilk BACK'i sistem (IME) olarak kendisi alır. Bunun için kod eklenmedi.
- Diğer sekmelerin davranışı değişmedi.
- Masaüstü kendi Escape işleyicisini kullanır, ona dokunulmadı.
- Activity yok edilmesi engellenmedi: son BACK'te uygulama yine çıkar (D-1 döngüsü aşağıda).

### Testler (önce başarısız, sonra geçen)

`home_back_navigation_test.dart`:
- Önce: `d5/before-1139253-…txt`, 3 başarısız.
- Eklenen testler:
  - Arama açıkken back'in talep edilmesi, aramayı kapatması ve sonucu temizlemesi; sonraki back'in sisteme gitmesi.
  - Çekmecenin aramadan önce kapanması.
  - Tekrarlanan aç/kapa.
  - Diğer sekmede eski davranışın korunması.
- Toplam 7 test.

### Cihaz doğrulaması (SQLite `7fbb61a`, `android/d5-device*.txt`, ekran görüntüleri `d5-*`)

| dizi | gözlem |
|---|---|
| Klavye açıkken | BACK1: klavye kapandı, arama açık. BACK2: arama kapandı, uygulama önde. BACK3: başlatıcıya çıkış, aynı PID |
| Sonuçlar, klavye kapalı | BACK aramayı kapattı, tüm liste geri geldi |
| Arama sonucundan makale | BACK makaleden arama sonuçlarına döndü. Arama alanı odağı geri aldığı için klavye yeniden açıldı: kapatmak için iki BACK daha gerekti. İkinci koşuda makale açılmadı (dokunuş eşleşmedi), sonuç ilk koşudan |
| Arama üstünde çekmece | BACK1: çekmece kapandı (klavye geri geldi). BACK2: klavye. BACK3: arama kapandı, uygulama önde (ekran görüntüsü `d5-rerun-d1-drawer.png`) |
| Yer imleri sekmesi | BACK uygulamadan çıkar (değişmedi) |

- Masaüstü Escape ve Ctrl+F Linux release'te denendi:
  - Ctrl+F aramaya odaklanıp süzdü.
  - Escape odağı bıraktı, sorguyu silmedi.
  - Escape odak okuma modundan çıktı.
- Davranış eski haliyle aynıdır.

UX notu (hata değil): çekmece kapanınca ya da makaleden dönülünce klavye arama alanıyla birlikte yeniden açılıyor.

## D-3: kabul kimliğinde widget güncellemesi

### Kök neden

`home_widget`, `androidName`'i uygulama kimliğine göre çözüyordu (`${context.packageName}.${name}`). Kabul derlemesinde (`applicationIdSuffix = ".acceptance"`) sonuç `io.devopen.dondurma.acceptance.widgets.…Receiver` oluyordu. Bu sınıf yoktur ve `ClassNotFoundException` verir.

### Düzeltme

- `qualifiedAndroidName` ile Kotlin namespace'indeki tam sınıf adı verildi (`io.devopen.dondurma.widgets.*Receiver`).
- Üretim kimliğinde `packageName` zaten bu namespace olduğundan çözülen sınıf aynıdır. Üretim kimliği değişmedi.
- Test (`widget_update_service_test.dart`, önce başarısız): güncelleme çağrısının iki alıcıyı tam adla istediğini doğrular.

### Doğrulama ve sınırı

- Cihazda logcat'te eski sürüm (PID 4787, 485a2f9) bu hatayı yazdı. Yeni sürümde yenilemeden sonra hata yok.
- **Widget'ın ana ekrana eklenmesi, güncellenmesi, dokunma, yeniden başlatma ve feed yenilemesiyle davranışı denenmedi.** Bunun için sahibin kendi başlatıcısına widget eklemesi gerekir, otomatikleştirilmedi.
- Hüküm: düzeltme uygulandı ve birim testiyle doğrulandı. Widget davranışı NOT TESTED.

## Yeni bulgular (bu sprintte düzeltilmedi)

- **D-6 (iOS Simulator'da gözlendi, neden doğrulanmadı):** ilk açılışta uygulama arayüzü, bildirim izni sorusu yanıtlanana kadar başlamıyor.
  - Simülatörde açılış ekranı ve soru görüldü. Soru yanıtlanmadığı için 300 sn içinde veritabanı oluşmadı.
  - Olası neden: `DarwinInitializationSettings(requestAlertPermission: true, …)` izni `NotificationService.init()` içinde istiyor ve `_startApp` bunu `runApp`'ten önce `await` ediyor.
  - macOS'ta gözlenmedi. Sonuç: [FINAL-CROSS-PLATFORM-ACCEPTANCE.md](FINAL-CROSS-PLATFORM-ACCEPTANCE.md).
- **Web, geri yükleme sonrası:** her yer iminde geçici "Could not save" etiketi görünüyor. Kalıcı kayıtlar yazılmadan önce durum haritası yükleniyor. Sayfa yeniden yüklenince kayboluyor (P3, UX).
- **Arama alanı Türkçe I folding'i yapmıyor** (yukarıda).
