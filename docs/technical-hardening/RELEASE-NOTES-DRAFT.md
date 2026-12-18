# Sürüm notları (taslak)

Sürüm **1.9.0+24** (1.8.0+23 tag'lendi ama yayımlanmadı). SQLite Android, iOS, macOS, Linux ve Windows'ta **varsayılan açık**. Kullanıcıya giden metin: kökteki `CHANGELOG.md` ve `fastlane/metadata/android/*/changelogs/24.txt`. Aşağıdaki maddeler önceki taslaktan kalma; mağaza metni 24.txt'tir.

## Kullanıcıya (TR)

- **Yedekler:** "Cihaza kaydet" ile alınan yedekler artık geri yüklenebiliyor.
- **Türkçe anahtar kelime filtreleri:** "İstanbul", "istanbul" ve "İSTANBUL" artık birbirini buluyor. "ılık" kuralı "ILIK" başlığını gizliyor; "ılık" ile "ilik" ayrı kalıyor.
- **Android'de geri tuşu:** arama açıkken önce aramayı kapatıyor, uygulamadan çıkmıyor.
- **Android bellek:** uygulamadan çıkıp tekrar girildiğinde bellek kullanımı artık birikmiyor.
- **iPhone ve Mac:** ilk açılış bildirim izni sorusunu beklemeden açılıyor.
- **Yedekten geri yükleme:** geri yüklenen yer imlerinde kısa süre görünen yanlış "Kaydedilemedi" etiketi kaldırıldı.
- **Genel:** kararlılık ve çevrimdışı arşiv iyileştirmeleri.

## For users (EN)

- **Backups:** backups saved with "Save to device" can now be restored.
- **Turkish keyword filters:** dotted and dotless I now match ("İstanbul", "istanbul" and "İSTANBUL" find each other). "ılık" and "ilik" stay distinct.
- **Android back:** back closes an open search before it leaves the app.
- **Android memory:** memory no longer builds up when you leave and reopen the app.
- **iPhone and Mac:** the first launch no longer waits for the notification permission prompt.
- **Restore:** restored bookmarks no longer briefly show a false "Could not save" label.
- **General:** stability and offline archive improvements.

## Para usuarios (ES)

- **Copias de seguridad:** las copias guardadas con "Guardar en el dispositivo" ya se pueden restaurar.
- **Filtros de palabras clave:** la I turca con y sin punto ya coincide correctamente.
- **Android, botón atrás:** con la búsqueda abierta, primero la cierra y no sale de la app.
- **Android, memoria:** la memoria ya no se acumula al salir y volver a entrar.
- **iPhone y Mac:** el primer inicio ya no espera la respuesta al permiso de notificaciones.
- **Restauración:** los marcadores restaurados ya no muestran por un momento un falso "No se pudo guardar".
- **General:** mejoras de estabilidad y del archivo sin conexión.

## Geliştirici notu (mağazaya girmez)

- **Arşiv:** native platformlarda ilk açılışta journal'dan SQLite'a göç (ADR-003). Geri alma build'i `DONDURMA_INDEXED_STORAGE=false` ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md), [SQLITE-ACTIVATION-REPORT.md](SQLITE-ACTIVATION-REPORT.md)).
- **Düzeltmeler:**
  - D-1: SQLite worker'ı Activity ile bitiyor.
  - D-2: SAF okuması sonuna kadar ve sınırlı.
  - D-3: widget alıcı adı.
  - D-4: Türkçe I politikası.
  - D-5: BACK sırası.
  - D-6: Darwin `initialize` izin istemiyor; izin açılıştan sonra tek kez isteniyor.
  - Web/genel: kaydı süren yer imi "kaydedilemedi" sayılmıyor.
  - Windows: stale-lock kurtarmasında paylaşım ihlali sınırlı yeniden denemeyle ele alınıyor.
- **Bilinen açıklar:** Arama alanında Türkçe I folding yok. D-3 widget cihazda yerleştirilerek denenmedi. Apple yalnızca CI VM ve Simulator'da doğrulandı.
