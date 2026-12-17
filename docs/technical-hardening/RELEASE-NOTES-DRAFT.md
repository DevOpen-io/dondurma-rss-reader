# Sürüm notları (taslak)

Sürüm numarası sahibin kararıdır (`1.8.0+23` değişmedi). SQLite bu notlarda **kapalı** varsayılır: bayrak varsayılanı `false`.

## Kullanıcıya (TR)

- **Yedekler:** "Cihaza kaydet" ile alınan yedekler artık geri yüklenebiliyor.
- **Türkçe anahtar kelime filtreleri:** "İstanbul", "istanbul" ve "İSTANBUL" artık birbirini buluyor. "ılık" kuralı "ILIK" başlığını gizliyor; "ılık" ile "ilik" ayrı kalıyor.
- **Android'de geri tuşu:** arama açıkken önce aramayı kapatıyor, uygulamadan çıkmıyor.
- **Android bellek:** uygulamadan çıkıp tekrar girildiğinde bellek kullanımı artık birikmiyor.
- **Genel:** kararlılık ve çevrimdışı arşiv iyileştirmeleri.

## For users (EN)

- **Backups:** backups saved with "Save to device" can now be restored.
- **Turkish keyword filters:** dotted and dotless I now match ("İstanbul", "istanbul" and "İSTANBUL" find each other). "ılık" and "ilik" stay distinct.
- **Android back:** back closes an open search before it leaves the app.
- **Android memory:** memory no longer builds up when you leave and reopen the app.
- **General:** stability and offline archive improvements.

## Para usuarios (ES)

- **Copias de seguridad:** las copias guardadas con "Guardar en el dispositivo" ya se pueden restaurar.
- **Filtros de palabras clave:** la I turca con y sin punto ya coincide correctamente.
- **Android, botón atrás:** con la búsqueda abierta, primero la cierra y no sale de la app.
- **Android, memoria:** la memoria ya no se acumula al salir y volver a entrar.
- **General:** mejoras de estabilidad y del archivo sin conexión.

## Geliştirici notu (mağazaya girmez)

- **Arşiv:** makale arşivi journal'lı dosyada (ADR-002). SQLite arşivi derlemede var ama bayrak kapalı. Etkinleştirme ayrı bir sürüm kararıdır ([STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md)).
- **Düzeltmeler:**
  - D-1: SQLite worker'ı Activity ile bitiyor.
  - D-2: SAF okuması sonuna kadar ve sınırlı.
  - D-3: widget alıcı adı.
  - D-4: Türkçe I politikası.
  - D-5: BACK sırası.
- **Bilinen açıklar:** D-6 (iOS ilk açılış bildirim izni bekleme, gözlem). Arama alanında Türkçe I folding yok. Web'de geri yükleme sonrası geçici "Could not save" etiketi.
