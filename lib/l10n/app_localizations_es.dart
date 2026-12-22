// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Lector de RSS';

  @override
  String get appName => 'Dondurma RSS Reader';

  @override
  String get feedsTab => 'Fuentes';

  @override
  String get foldersTab => 'Categorías';

  @override
  String get bookmarksTab => 'Marcadores';

  @override
  String get settingsTab => 'Ajustes';

  @override
  String get myFeeds => 'Mis Fuentes';

  @override
  String get searchFeeds => 'Buscar fuentes...';

  @override
  String get today => 'Hoy';

  @override
  String get yesterday => 'Ayer';

  @override
  String get older => 'Anteriores';

  @override
  String get subscribedOnly => 'Solo suscripciones';

  @override
  String get noFeedsFound =>
      'No se encontraron fuentes. Añade una nueva fuente con el botón +.';

  @override
  String noFeedsInCategory(String category) {
    return 'No se encontraron fuentes en $category.';
  }

  @override
  String get noFeedsMatchFilter =>
      'Ninguna fuente coincide con tu filtro actual.';

  @override
  String get offlineBanner =>
      'Estás sin conexión: mostrando artículos en caché.';

  @override
  String get loadMore => 'Cargar más';

  @override
  String get allCaughtUp => 'Estás al día ✓';

  @override
  String get noBookmarks => 'Aún no hay artículos marcados.';

  @override
  String get noFolders =>
      'Aún no hay categorías. Añade una categoría para organizar tus fuentes.';

  @override
  String get renameFolder => 'Renombrar categoría';

  @override
  String get changeIcon => 'Cambiar icono';

  @override
  String get emojiLabel => 'Emoji';

  @override
  String get folderName => 'Nombre de la categoría';

  @override
  String get deleteFolder => 'Eliminar categoría';

  @override
  String deleteFolderConfirm(String categoryName, int feedCount) {
    String _temp0 = intl.Intl.pluralLogic(
      feedCount,
      locale: localeName,
      other:
          'Esto eliminará permanentemente las $feedCount fuentes RSS que contiene de tus suscripciones.',
      one:
          'Esto eliminará permanentemente la fuente RSS que contiene de tus suscripciones.',
    );
    return '¿Seguro que quieres eliminar la categoría \"$categoryName\"?\n\n$_temp0';
  }

  @override
  String deleteEmptyFolderConfirm(String categoryName) {
    return '¿Eliminar la categoría vacía \"$categoryName\"?';
  }

  @override
  String get deleteAll => 'Eliminar todo';

  @override
  String get markAllAsRead => 'Marcar todo como leído';

  @override
  String get markReadAll => 'Todos los artículos';

  @override
  String get markReadOlderThanDay => 'Con más de un día';

  @override
  String get markReadOlderThanWeek => 'Con más de una semana';

  @override
  String get markReadAction => 'Marcar como leído';

  @override
  String get markReadOnScroll => 'Marcar como leído al desplazar';

  @override
  String get markReadOnScrollDesc =>
      'Los artículos que dejas atrás en la lista se marcan como leídos';

  @override
  String get editFeed => 'Editar fuente';

  @override
  String get feedName => 'Nombre de la fuente';

  @override
  String get feedUrl => 'URL de la fuente';

  @override
  String get deleteFeed => 'Eliminar fuente';

  @override
  String deleteFeedConfirm(String feedName) {
    return '¿Seguro que quieres eliminar \"$feedName\" por completo de tus suscripciones?';
  }

  @override
  String get cancel => 'Cancelar';

  @override
  String get save => 'Guardar';

  @override
  String get delete => 'Eliminar';

  @override
  String get reset => 'Restablecer';

  @override
  String get addRssFeed => 'Añadir fuente RSS';

  @override
  String get addFeedSubtitle =>
      'Pega la dirección de un sitio o de una fuente para suscribirte';

  @override
  String get addingFeed => 'Añadiendo…';

  @override
  String get feedUrlLabel => 'URL de la fuente';

  @override
  String get feedUrlHint => 'p. ej. https://techcrunch.com/feed/';

  @override
  String get siteNameLabel => 'Nombre del sitio';

  @override
  String get categoryOptional => 'Categoría (opcional)';

  @override
  String get categoryHint => 'Tecnología, Noticias, etc.';

  @override
  String get pleaseEnterUrl => 'Introduce una URL';

  @override
  String get pleaseEnterValidUrl => 'Introduce una URL válida';

  @override
  String get pleaseEnterName => 'Introduce un nombre';

  @override
  String get saveFeed => 'Guardar fuente';

  @override
  String get feedAlreadyExists => 'Esta fuente ya existe.';

  @override
  String get duplicateSubscription =>
      'Suscripción duplicada: la misma fuente ya está añadida.';

  @override
  String lastFetchFailed(Object error) {
    return 'La última actualización falló: $error';
  }

  @override
  String get feedErrorNetwork => 'No se pudo conectar';

  @override
  String get feedErrorGone => 'Feed no encontrado';

  @override
  String get feedErrorBlocked => 'El sitio denegó el acceso';

  @override
  String feedErrorServer(Object code) {
    return 'Error del servidor ($code)';
  }

  @override
  String get feedErrorNotFeed => 'La dirección es una página web, no un feed';

  @override
  String get feedErrorParse => 'No se pudo leer el feed';

  @override
  String get feedErrorUnknown => 'No se pudo actualizar';

  @override
  String get feedEmpty => 'Este feed no tiene artículos';

  @override
  String get categories => 'Categorías';

  @override
  String get allNews => 'Todas las noticias';

  @override
  String get allArticles => 'Todos los artículos';

  @override
  String get semanticAncestorCategory => 'Contiene la fuente seleccionada';

  @override
  String get uncategorized => 'Sin categoría';

  @override
  String get randomBlogs => 'Blogs variados';

  @override
  String get discover => 'Descubrir';

  @override
  String get suggestedFeeds => 'Fuentes sugeridas';

  @override
  String get whatIsRss => '¿Qué es RSS?';

  @override
  String get all => 'Todo';

  @override
  String get noFeedsInThisCategory => 'No hay fuentes en esta categoría';

  @override
  String get addSubscription => 'Añadir suscripción';

  @override
  String addSubscriptionConfirm(String name) {
    return '¿Quieres añadir \"$name\" a tu lista de fuentes?';
  }

  @override
  String get addSource => 'Suscribirse';

  @override
  String get subscribed => 'Suscrito';

  @override
  String get undo => 'Deshacer';

  @override
  String addedSubscription(String name) {
    return '¡$name añadido a tus suscripciones!';
  }

  @override
  String removedSubscription(String name) {
    return '$name eliminado de tus suscripciones.';
  }

  @override
  String get suggestedFeedsWarning =>
      'Advertencia: algunas fuentes RSS pueden estar rotas o dejar de funcionar.';

  @override
  String get errorLoadingSuggestedFeeds =>
      'No se pudieron cargar las fuentes sugeridas. Inténtalo de nuevo más tarde.';

  @override
  String get general => 'General';

  @override
  String get theme => 'Tema';

  @override
  String get language => 'Idioma';

  @override
  String get changeAppLanguage => 'Cambiar el idioma de la aplicación';

  @override
  String get timeFormat => 'Formato de hora';

  @override
  String get timeFormatSystem => 'Predeterminado del sistema';

  @override
  String get timeFormat12h => '12 horas';

  @override
  String get timeFormat24h => '24 horas';

  @override
  String get dataAndStorage => 'Datos y almacenamiento';

  @override
  String get offlineCacheLimit => 'Límite de caché sin conexión';

  @override
  String get none => 'Ninguno';

  @override
  String get autoRefreshFeeds => 'Actualización automática';

  @override
  String get thirtySeconds => '30 segundos';

  @override
  String get oneMinute => '1 minuto';

  @override
  String get fiveMinutes => '5 minutos';

  @override
  String get clearCache => 'Vaciar caché';

  @override
  String get clearCacheDesc =>
      'Borra el texto y las imágenes de artículos guardados temporalmente para liberar espacio. Los marcadores se conservan. Si el límite de caché sigue por encima de cero, el contenido puede prepararse de nuevo en la próxima actualización.';

  @override
  String get cacheClearedSuccess => 'Caché vaciada correctamente.';

  @override
  String get cacheClearFailed =>
      'No se pudo vaciar toda la caché. Inténtalo de nuevo.';

  @override
  String get syncBackground => 'Sincronización automática';

  @override
  String get syncBackgroundDesc =>
      'Obtiene automáticamente artículos nuevos en la app y en segundo plano';

  @override
  String get exportSubscriptions => 'Exportar suscripciones (OPML)';

  @override
  String get exportSubscriptionsDesc =>
      'Haz una copia de seguridad de tus fuentes en un archivo';

  @override
  String get noSubscriptionsToExport => 'No hay suscripciones para exportar.';

  @override
  String get exportSuccess => 'Suscripciones exportadas correctamente.';

  @override
  String get exportFailed => 'Error al exportar. Inténtalo de nuevo.';

  @override
  String get importSubscriptions => 'Importar suscripciones (OPML)';

  @override
  String get importSubscriptionsDesc =>
      'Restaura fuentes desde un archivo OPML';

  @override
  String get exportBackup => 'Exportar copia de seguridad';

  @override
  String get exportBackupDesc =>
      'Fuentes, carpetas, ajustes, marcadores y leídos en un solo archivo';

  @override
  String get restoreBackup => 'Restaurar copia de seguridad';

  @override
  String get restoreBackupDesc =>
      'Añade las fuentes, marcadores y leídos de una copia y aplica sus ajustes';

  @override
  String get restoreBackupConfirm =>
      'Las fuentes, carpetas, marcadores y leídos de la copia se añaden a lo que ya tienes. Tus ajustes se reemplazan por los de la copia.';

  @override
  String get restoreAction => 'Restaurar';

  @override
  String backupRestored(int feeds, int bookmarks) {
    return 'Copia restaurada · fuentes añadidas: $feeds, marcadores: $bookmarks';
  }

  @override
  String get backupInvalid =>
      'Este archivo no es una copia de seguridad de Dondurma.';

  @override
  String get backupTooNew =>
      'Esta copia es de una versión más nueva de la app. Actualiza la app primero.';

  @override
  String get backupUnreadable =>
      'No se pudo leer el archivo. Intenta elegirlo de nuevo.';

  @override
  String get backupTooLarge =>
      'Este archivo es demasiado grande para ser una copia de seguridad de Dondurma.';

  @override
  String get restoreFailed =>
      'No se pudo restaurar la copia. Parte de ella puede estar ya aplicada.';

  @override
  String get noFeedsFoundOrCancelled =>
      'No se encontraron fuentes o la importación se canceló.';

  @override
  String importedFeeds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'nuevas fuentes',
      one: 'nueva fuente',
    );
    return 'Se importaron $count $_temp0.';
  }

  @override
  String get allFeedsExist =>
      'Todas las fuentes ya existen: no se importó nada nuevo.';

  @override
  String get about => 'Acerca de';

  @override
  String get version => 'Versión';

  @override
  String get versionDesc => 'Compilación actual de Dondurma RSS Reader';

  @override
  String get displayAndReadability => 'Pantalla y legibilidad';

  @override
  String get fontSize => 'Tamaño de fuente';

  @override
  String get fontSizeSmall => 'Pequeño';

  @override
  String get fontSizeMedium => 'Mediano';

  @override
  String get fontSizeLarge => 'Grande';

  @override
  String get fontSizeXl => 'Extra grande';

  @override
  String get typeface => 'Tipografía del artículo';

  @override
  String get typefaceDefault => 'Igual que la app';

  @override
  String get typefaceMono => 'Monoespaciada';

  @override
  String get appFont => 'Fuente de la app';

  @override
  String get appFontSystem => 'Fuente del sistema';

  @override
  String get lineSpacing => 'Interlineado';

  @override
  String get lineSpacingTight => 'Compacto';

  @override
  String get lineSpacingNormal => 'Normal';

  @override
  String get lineSpacingRelaxed => 'Amplio';

  @override
  String get readingWidth => 'Ancho de lectura';

  @override
  String get readingWidthComfortable => 'Cómodo';

  @override
  String get readingWidthExpanded => 'Expandido';

  @override
  String get readingWidthFull => 'Ancho completo';

  @override
  String get articleListStyle => 'Lista de artículos';

  @override
  String get articleListCards => 'Tarjetas';

  @override
  String get articleListRows => 'Lista';

  @override
  String get contentFiltering => 'Filtrado de contenido';

  @override
  String get globalExcludedKeywords => 'Palabras clave excluidas globales';

  @override
  String get globalExcludedKeywordsDesc =>
      'Oculta los artículos que contengan estas palabras en todas las fuentes';

  @override
  String get excludedKeywords => 'Palabras clave excluidas';

  @override
  String get excludedKeywordsHint => 'p. ej. anuncio, patrocinado, spoiler';

  @override
  String get commaSeparated => 'Separadas por comas';

  @override
  String get addKeyword => 'Añadir palabra clave';

  @override
  String get noKeywordsAdded => 'Aún no se han añadido palabras clave.';

  @override
  String get openInBrowser => 'Abrir en el navegador';

  @override
  String get shareArticle => 'Compartir artículo';

  @override
  String get focusReadMode => 'Modo de lectura enfocada';

  @override
  String get exitFocusMode => 'Salir del modo de lectura';

  @override
  String get readOnOriginalWebpage => 'Leer en la página web original';

  @override
  String get invalidUrlFormat => 'Formato de URL no válido';

  @override
  String get close => 'Cerrar';

  @override
  String get openImage => 'Abrir imagen';

  @override
  String get openLink => 'Abrir enlace';

  @override
  String get readAloud => 'Leer en voz alta';

  @override
  String get readingAloud => 'Leyendo en voz alta';

  @override
  String get readingPaused => 'Lectura en pausa';

  @override
  String get pauseReading => 'Pausar';

  @override
  String get resumeReading => 'Reanudar';

  @override
  String get stopReading => 'Dejar de leer';

  @override
  String get readAloudFailed => 'No se pudo leer el artículo en voz alta.';

  @override
  String get readingLanguage => 'Idioma de lectura';

  @override
  String readingLanguageCurrent(String language) {
    return 'Idioma de lectura: $language';
  }

  @override
  String get readingLanguageAutomatic => 'Automático';

  @override
  String readingLanguageDetected(String language) {
    return 'Detectado: $language';
  }

  @override
  String get openInExternalBrowser => 'Abrir en navegador externo';

  @override
  String get back => 'Atrás';

  @override
  String get forward => 'Adelante';

  @override
  String get refresh => 'Actualizar';

  @override
  String refreshingFeeds(int completed, int total) {
    return 'Actualizando fuentes · $completed / $total';
  }

  @override
  String get updatedJustNow => 'Actualizado ahora';

  @override
  String refreshSummaryFailed(int checked, int failed) {
    return '$checked comprobados · $failed fallidos';
  }

  @override
  String refreshToastSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'RSS actualizado: $count fuentes actualizadas',
      one: 'RSS actualizado: 1 fuente actualizada',
    );
    return '$_temp0';
  }

  @override
  String refreshToastPartial(int successful, int failed, int skipped) {
    return 'RSS actualizado: $successful correctas, $failed fallidas, $skipped omitidas';
  }

  @override
  String refreshToastFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron actualizar $count fuentes RSS',
      one: 'No se pudo actualizar 1 fuente RSS',
    );
    return '$_temp0';
  }

  @override
  String get refreshToastEmpty =>
      'No hay fuentes para actualizar — añade una primero';

  @override
  String get brightness => 'Brillo';

  @override
  String get brightnessSystem => 'Sistema';

  @override
  String get brightnessLight => 'Claro';

  @override
  String get brightnessDark => 'Oscuro';

  @override
  String get manageFeeds => 'Gestionar fuentes';

  @override
  String get noFeedsSubscribed =>
      'No hay fuentes suscritas.\nAñade una desde la pantalla principal.';

  @override
  String get removeFeed => 'Eliminar fuente';

  @override
  String removeFeedConfirm(String name) {
    return '¿Seguro que quieres dejar de seguir \"$name\"?';
  }

  @override
  String get remove => 'Eliminar';

  @override
  String get addFolder => 'Añadir categoría';

  @override
  String get newFolderName => 'Nombre de la nueva categoría';

  @override
  String get folderAlreadyExists => 'Ya existe una categoría con este nombre.';

  @override
  String get pleaseEnterFolderName => 'Introduce un nombre de categoría';

  @override
  String get moveToFolder => 'Mover a categoría';

  @override
  String get moveFeed => 'Mover fuente';

  @override
  String feedMovedToFolder(String feedName, String folderName) {
    return '\"$feedName\" se movió a la categoría \"$folderName\"';
  }

  @override
  String get notifications => 'Notificaciones';

  @override
  String get enableNotifications => 'Activar notificaciones';

  @override
  String get enableNotificationsDesc =>
      'Recibe notificaciones sobre artículos nuevos';

  @override
  String get digestMode => 'Modo de notificación';

  @override
  String get digestInstant => 'Instantáneo';

  @override
  String get digestDaily => 'Resumen diario';

  @override
  String get digestWeekly => 'Resumen semanal';

  @override
  String get quietHours => 'Horas de silencio';

  @override
  String get quietHoursDesc =>
      'Silencia las notificaciones durante estas horas';

  @override
  String get quietHoursEnabled => 'Activar horas de silencio';

  @override
  String get quietHoursFrom => 'Desde';

  @override
  String get quietHoursTo => 'Hasta';

  @override
  String newArticlesNotification(int count) {
    return '$count artículos nuevos';
  }

  @override
  String get feedNotifications => 'Notificaciones de fuentes';

  @override
  String get notificationsNotSupported =>
      'Las notificaciones no son compatibles con esta plataforma';

  @override
  String get notificationsSupportedPlatforms =>
      'Plataformas compatibles: Android, iOS';

  @override
  String get fullTextExtraction => 'Modo de texto completo';

  @override
  String get fullTextExtractionDesc =>
      'Obtiene el contenido completo de la página web original';

  @override
  String get fullTextLoading => 'Cargando el artículo completo…';

  @override
  String get fullTextFailed =>
      'No se pudo cargar el contenido completo. Mostrando el resumen de la fuente.';

  @override
  String get feedHasFullArticle =>
      'Esta fuente ya incluye el artículo completo.';

  @override
  String get fullTextToggle => 'Texto completo';

  @override
  String get readingModeLabel => 'Modo de lectura';

  @override
  String get modeShort => 'Resumen';

  @override
  String get modeFull => 'Artículo completo';

  @override
  String get fullTextDefault => 'Predeterminado';

  @override
  String get fullTextOn => 'Activado';

  @override
  String get fullTextOff => 'Desactivado';

  @override
  String get refreshInterval => 'Frecuencia de actualización';

  @override
  String get refreshIntervalDefault => 'Predeterminado';

  @override
  String get refreshEveryHour => 'Cada hora';

  @override
  String get refreshEvery6Hours => 'Cada 6 horas';

  @override
  String get refreshDaily => 'Una vez al día';

  @override
  String get searchHistory => 'Historial de búsqueda';

  @override
  String get clearSearchHistory => 'Borrar historial de búsqueda';

  @override
  String get clearSearchHistoryDesc => 'Elimina todas las búsquedas guardadas';

  @override
  String get searchHistoryCleared => 'Historial de búsqueda borrado.';

  @override
  String get recentSearches => 'Búsquedas recientes';

  @override
  String get factoryReset => 'Restablecer de fábrica';

  @override
  String get factoryResetDesc =>
      'Borra todos los datos y restaura la configuración predeterminada';

  @override
  String get factoryResetConfirmTitle => '¿Estás seguro?';

  @override
  String get factoryResetConfirmDesc =>
      'Borra permanentemente fuentes y carpetas, marcadores con su texto e imágenes guardadas, ajustes, historial, descargas pendientes, contenido de widgets y notificaciones, y sesiones del navegador integrado — las sesiones de sitios pueden cerrarse. Los permisos del sistema, la ubicación del widget, el navegador externo y los archivos exportados no se ven afectados. No se puede deshacer.';

  @override
  String get factoryResetSuccess => 'Se han borrado todos los datos y ajustes.';

  @override
  String get factoryResetPartialError =>
      'El restablecimiento se completó, pero algunos datos sin conexión no se pudieron borrar. Se limpiarán automáticamente más tarde.';

  @override
  String get factoryResetNotStarted =>
      'No se pudo iniciar el restablecimiento. No se borró nada; inténtalo de nuevo.';

  @override
  String get lifecycleProtectionUnavailable =>
      'No se pudo iniciar la protección del almacenamiento. La actualización y el guardado sin conexión están en pausa hasta que se recupere; tus datos no cambiaron.';

  @override
  String get articleStatusReadyInCache => 'Listo en caché';

  @override
  String get articleStatusSavedCopyReady => 'Copia guardada lista';

  @override
  String get articleStatusTextSaved => 'Texto guardado';

  @override
  String get articleStatusTextCached => 'Texto en caché';

  @override
  String get articleStatusSaveRequested => 'Guardado solicitado';

  @override
  String get articleStatusCouldNotSave => 'No se pudo guardar';

  @override
  String get articleStatusRssSaved => 'Texto RSS guardado';

  @override
  String get articleStatusSummaryOnlySaved =>
      'Solo se guardó el resumen de la fuente';

  @override
  String get articleStatusRssCached => 'Texto RSS en caché';

  @override
  String get articleStatusReadableSession => 'Se puede leer en esta sesión';

  @override
  String get articleWaitUnmetered => 'Esperando red sin límite';

  @override
  String articleWaitRetryEarliest(String time) {
    return 'Reintento permitido a lo más pronto a las $time';
  }

  @override
  String get articleWaitServer => 'Esperando la fuente';

  @override
  String get articleWaitUnavailable => 'Contenido no disponible';

  @override
  String articleImagesCount(int done, int total) {
    return 'Imágenes $done/$total';
  }

  @override
  String get articleRetryMissing => 'Reintentar partes faltantes';

  @override
  String get articleRetrySave => 'Reintentar guardar';

  @override
  String get articleSavedCopyNotice =>
      'Copia guardada — no se pudo obtener la versión actual';

  @override
  String get articleSavedDateUnknown => 'Fecha de guardado desconocida';

  @override
  String get articleSessionOnlyNote =>
      'El texto actual solo se puede leer en esta sesión; falló el guardado permanente';

  @override
  String get articleArchiveMigrating =>
      'La biblioteca sin conexión se está actualizando. Los artículos guardados aparecerán al terminar.';

  @override
  String get articleArchiveUnavailable =>
      'La biblioteca sin conexión no se puede abrir ahora. Los artículos guardados no se eliminaron.';

  @override
  String get browserMode => 'Modo de navegador';

  @override
  String get browserBuiltin => 'Navegador integrado';

  @override
  String get browserExternal => 'Navegador externo';

  @override
  String get browserSystem => 'Navegador del sistema en la app';

  @override
  String get browserSystemMobileOnly =>
      'El navegador del sistema en la app solo está disponible en dispositivos móviles (Android e iOS)';

  @override
  String get adBlocker => 'Bloqueador de anuncios';

  @override
  String get adBlockerDesc =>
      'Bloquea anuncios y rastreadores en el navegador integrado';

  @override
  String get webviewDarkMode => 'Modo oscuro del navegador integrado';

  @override
  String get webviewDarkModeDesc =>
      'Aplica el modo oscuro a los artículos vistos dentro de la app';

  @override
  String get semanticToggleRead => 'Cambiar estado de lectura';

  @override
  String get semanticToggleBookmark => 'Cambiar marcador';

  @override
  String get semanticMarkAsRead => 'Marcar como leído';

  @override
  String get semanticMarkAsUnread => 'Marcar como no leído';

  @override
  String get semanticBookmark => 'Marcar artículo';

  @override
  String get semanticRemoveBookmark => 'Quitar marcador';

  @override
  String get removeBookmarkTitle => '¿Quitar el marcador?';

  @override
  String get removeBookmarkConfirm =>
      'Se quitará la protección permanente. Es posible que la última copia ya no esté disponible en la fuente; puede quedar una copia temporal o compartida normal.';

  @override
  String get bookmarkRemoveFailed =>
      'No se pudo quitar el marcador. Inténtalo de nuevo.';

  @override
  String get semanticArticleRead => 'Artículo leído';

  @override
  String get semanticArticleUnread => 'Artículo no leído';

  @override
  String semanticOpenArticle(String title) {
    return 'Abrir artículo: $title';
  }

  @override
  String semanticSettingInfo(String setting) {
    return 'Acerca de $setting';
  }

  @override
  String get semanticFilterUnread => 'Filtrar artículos no leídos';

  @override
  String get semanticShowAll => 'Mostrar todos los artículos';

  @override
  String get semanticOpenSearch => 'Abrir búsqueda';

  @override
  String get semanticCloseSearch => 'Cerrar búsqueda';

  @override
  String get semanticAddFeed => 'Añadir nueva fuente';

  @override
  String get addFeedButton => 'Añadir fuente';

  @override
  String get semanticOfflineCached => 'Disponible sin conexión';

  @override
  String get debugScreen => 'Consola de depuración';

  @override
  String get debugScreenDesc =>
      'Diagnóstico interno y métricas de almacenamiento';

  @override
  String get syncStatus => 'Estado de sincronización';

  @override
  String get syncActive => 'Activa';

  @override
  String get syncInactive => 'Inactiva';

  @override
  String get syncInProgress => 'Sincronizando…';

  @override
  String get lastSyncTime => 'Última sincronización';

  @override
  String get lastSyncDuration => 'Duración de la sincronización';

  @override
  String get noSyncYet => 'Aún no hay sincronización';

  @override
  String get hiveStorage => 'Almacenamiento Hive';

  @override
  String get settingsBoxSize => 'Caja de ajustes';

  @override
  String get feedsBoxSize => 'Caja de fuentes';

  @override
  String get bookmarksBoxSize => 'Caja de marcadores';

  @override
  String get dataSummary => 'Resumen de datos';

  @override
  String get totalArticlesCached => 'Artículos en caché';

  @override
  String get readArticles => 'Artículos leídos';

  @override
  String get bookmarkedArticles => 'Artículos marcados';

  @override
  String get subscribedFeeds => 'Fuentes suscritas';

  @override
  String get backgroundSync => 'Sincronización en segundo plano';

  @override
  String estimatedReadTime(int minutes) {
    return '$minutes min de lectura';
  }

  @override
  String get lessThanOneMinRead => 'Menos de 1 min de lectura';

  @override
  String articlePosition(int current, int total) {
    return '$current de $total';
  }

  @override
  String get semanticNextArticle => 'Artículo siguiente';

  @override
  String get semanticPreviousArticle => 'Artículo anterior';

  @override
  String get semanticReadingProgress => 'Progreso de lectura';

  @override
  String get whatIsRssTitle1 => 'Tu periódico personal';

  @override
  String get whatIsRssDesc1 =>
      'Piensa en RSS como un sistema de entrega de periódicos personalizado. En lugar de visitar 10 sitios web diferentes cada día para comprobar si hay artículos nuevos, solo tienes que darle a esta app la \"dirección RSS\" del sitio.\n\nCuando el sitio publica algo nuevo, llega automáticamente a tu fuente. Sin algoritmos que decidan lo que ves, sin distracciones y sin bandejas de entrada saturadas.';

  @override
  String get whatIsRssTitle2 => '¿Cómo encontrar nuevas fuentes RSS?';

  @override
  String get whatIsRssDesc2 =>
      'Encontrar fuentes es más fácil de lo que crees. Estas son las formas más comunes:';

  @override
  String get whatIsRssMethod1Title => 'Busca el icono';

  @override
  String get whatIsRssMethod1Desc =>
      'Muchos blogs y sitios de noticias tienen un icono RSS específico en su página principal o en el pie de página.';

  @override
  String get whatIsRssMethod2Title => 'Pega la dirección de la fuente';

  @override
  String get whatIsRssMethod2Desc =>
      'Cuando toques \'Añadir fuente\', pega la dirección RSS del sitio. La mayoría de los sitios usan su dirección web más /feed o /rss (como techcrunch.com/feed). ¿No sabes por dónde empezar? Explora las Fuentes sugeridas.';

  @override
  String get whatIsRssMethod3Title => 'Usa las fuentes sugeridas';

  @override
  String get whatIsRssMethod3Desc =>
      '¿No sabes por dónde empezar? Consulta la sección \'Fuentes sugeridas\' del menú para explorar listas seleccionadas de buen contenido organizadas por categoría.';

  @override
  String get gotItLetsRead => '¡Entendido, a leer!';

  @override
  String get contactUs => 'Contacta con nosotros';

  @override
  String get contactUsDesc => 'Envíanos comentarios o informa de un problema';

  @override
  String get privacyPolicy => 'Política de privacidad';

  @override
  String get privacyPolicyDesc => 'Cómo gestionamos tus datos';

  @override
  String get termsOfService => 'Términos de servicio';

  @override
  String get termsOfServiceDesc => 'Términos y condiciones de uso';

  @override
  String get openSourceLicenses => 'Licencias de código abierto';

  @override
  String get openSourceLicensesDesc =>
      'Librerías de terceros utilizadas en esta app';

  @override
  String get developerInfo => 'Desarrollado por DevOpen';

  @override
  String get developerInfoDesc => 'Talha Aksoy & Eren Gün';

  @override
  String get tabGlobal => 'Global';

  @override
  String get tabTurkish => 'Turco';

  @override
  String get categoriesSheetTitle => 'Categorías';

  @override
  String get onboardingTitle => 'Elige tus intereses';

  @override
  String get onboardingSubtitle =>
      'Elige las categorías que quieres seguir. Añadiremos las mejores fuentes para que empieces.';

  @override
  String get onboardingContinue => 'Empezar';

  @override
  String get onboardingExploreHint =>
      'Puedes descubrir más fuentes cuando quieras en Fuentes sugeridas.';

  @override
  String get onboardingLoadError =>
      'No se pudieron cargar las categorías. Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String get onboardingSkip => 'Omitir por ahora';

  @override
  String get addCategoryEmptyHint =>
      'Añade una categoría para organizar tus fuentes.';

  @override
  String get siteNameHint => 'TechCrunch, BBC News…';

  @override
  String get folderNameHint => 'Tecnología, Deportes, Finanzas…';

  @override
  String get aboutApp => 'Acerca de la app';

  @override
  String get lastUpdated => 'Última actualización: junio de 2026';

  @override
  String get translateArticle => 'Traducir artículo';

  @override
  String get translationSourceLang => 'De';

  @override
  String get translationTargetLang => 'A';

  @override
  String get translationTranslate => 'Traducir';

  @override
  String get translationClear => 'Mostrar original';

  @override
  String get translationInProgress => 'Traduciendo…';

  @override
  String get translationError => 'Error de traducción. Inténtalo de nuevo.';

  @override
  String get translationSwapLanguages => 'Intercambiar idiomas';

  @override
  String get translationNeedsDownload =>
      'Se necesitan paquetes de idioma para traducir.';

  @override
  String get translationGoToDownload => 'Descargar paquetes de idioma';

  @override
  String get languagePacks => 'Paquetes de idioma';

  @override
  String get languagePacksDesc =>
      'Gestiona los modelos de traducción del dispositivo';

  @override
  String get languagePackDownload => 'Descargar';

  @override
  String get languagePackDelete => 'Eliminar';

  @override
  String get languagePackRequired => 'Necesario';

  @override
  String get languagePackDownloading => 'Descargando…';

  @override
  String get languagePackCheckingStatus => 'Comprobando…';

  @override
  String get bookmarksSwipeHint =>
      'Desliza un artículo hacia la izquierda para guardarlo aquí.';

  @override
  String get readSwipeHint =>
      'Consejo: desliza un artículo hacia la derecha para marcarlo como leído o no leído.';

  @override
  String get retry => 'Reintentar';

  @override
  String get feedAddError =>
      'No se encontró una fuente en esta dirección. Comprueba la URL o prueba con la página principal del sitio.';

  @override
  String get backupExported => 'Copia exportada.';

  @override
  String get addFeedOffline =>
      'Sin conexión. Inténtalo de nuevo cuando estés conectado.';

  @override
  String get chooseFeed => 'Elige una fuente';

  @override
  String get noLinkInShare =>
      'El texto compartido no tiene ningún enlace que seguir.';

  @override
  String get keywordRulesHelp =>
      'Una palabra o frase coincide con palabras completas. Escribe /…/ para un patrón; empieza con title: para buscar solo en títulos.';

  @override
  String get invalidKeywordRule => 'Este patrón no es válido.';

  @override
  String get keywordRuleInvalidStored =>
      'Esta regla no se puede aplicar. Tócala para editarla o elimínala.';

  @override
  String get keywordRuleTooSlow =>
      'Este patrón tardó demasiado y está en pausa. Tócalo para simplificarlo o elimínalo.';

  @override
  String get readKeywords => 'Marcar como leído automáticamente';

  @override
  String get readKeywordsDesc =>
      'Los artículos que coincidan se marcan como leídos al llegar';

  @override
  String get onlyKeywords => 'Mostrar solo coincidencias';

  @override
  String get editTags => 'Etiquetas';

  @override
  String get editTagsHint => 'editar etiquetas';

  @override
  String get addTagHint => 'Nueva etiqueta';

  @override
  String get tagsAll => 'Todas';

  @override
  String get tagHint => 'Mantén pulsado un marcador para etiquetarlo';

  @override
  String get saveSearch => 'Guardar búsqueda';

  @override
  String get savedSearches => 'Búsquedas guardadas';

  @override
  String get savedSearchName => 'Nombre';

  @override
  String get searchSaved => 'Búsqueda guardada';

  @override
  String get saveToDevice => 'Guardar en el dispositivo';

  @override
  String get shareFile => 'Compartir';

  @override
  String get rename => 'Renombrar';

  @override
  String get tagHintDesktop =>
      'Haz clic derecho en un marcador para etiquetarlo';

  @override
  String get clearFilters => 'Mostrar todos los artículos';

  @override
  String get thirtyMinutes => '30 minutos';

  @override
  String get semanticCategoryOptions => 'Opciones de categoría';

  @override
  String get filterSheetTitle => 'Filtrar';

  @override
  String get filterReadStatus => 'Estado de lectura';

  @override
  String get filterOptionUnread => 'No leído';

  @override
  String get filterOptionRead => 'Leído';

  @override
  String get filterApply => 'Aplicar filtros';

  @override
  String get filterClear => 'Borrar filtros';

  @override
  String get linkCopiedToClipboard => 'Enlace copiado al portapapeles';

  @override
  String get selectArticleToRead => 'Selecciona un artículo para leer';

  @override
  String get previousArticle => 'Artículo anterior';

  @override
  String get nextArticle => 'Siguiente artículo';

  @override
  String get searchArticles => 'Buscar artículos';

  @override
  String get articles => 'Artículos';

  @override
  String get refreshFeeds => 'Actualizar fuentes';

  @override
  String get legacyArchive => 'Archivo heredado';

  @override
  String get legacyArchiveDesc =>
      'Copias guardadas antes de la actualización por origen cuyo origen no se pudo comprobar';

  @override
  String get legacyArchiveEmpty => 'No hay copias heredadas.';

  @override
  String get legacyArchiveUnverified =>
      'Origen no verificado: se muestra tal como se guardó y nunca se asocia a un artículo del feed.';

  @override
  String get timeNow => 'ahora';

  @override
  String timeMinutesShort(int count) {
    return '$count min';
  }

  @override
  String timeHoursShort(int count) {
    return '$count h';
  }

  @override
  String timeDaysShort(int count) {
    return '$count d';
  }

  @override
  String get swipeMarkedRead => 'Marcado como leído';

  @override
  String get swipeMarkedUnread => 'Marcado como no leído';

  @override
  String get feedOptions => 'Opciones de la fuente';

  @override
  String get appIcon => 'Icono de la app';

  @override
  String get appIconDefault => 'Clásico';

  @override
  String get appIconDisco => 'Disco';

  @override
  String get appIconMelting => 'Derretido';

  @override
  String get appIconMidnight => 'Medianoche';

  @override
  String get appIconWinter => 'Invierno';

  @override
  String get appIconSummer => 'Verano';

  @override
  String get appIconBreakingNews => 'Última hora';

  @override
  String get appIconPastel => 'Pastel';

  @override
  String get appIconRetro => 'Retro 8 bits';

  @override
  String get appIconChangeFailed => 'No se pudo cambiar el icono de la app';

  @override
  String get appIconNoteAndroid =>
      'El icono cambia cuando sales de la app; la pantalla de inicio puede tardar un momento en mostrarlo.';

  @override
  String get appIconNoteMacos =>
      'Cambia el icono del Dock mientras la app está abierta. Finder mantiene el icono clásico.';

  @override
  String get restoreRecoveryTitle =>
      'Se interrumpió la restauración de una copia';

  @override
  String get restoreRecoveryFailed =>
      'La app no pudo terminar de deshacer una restauración interrumpida. Tus datos se mantienen como están y no se cambia nada hasta resolverlo. Si el dispositivo tiene poco espacio, libera algo y vuelve a intentarlo.';

  @override
  String get restoreRecoveryCorrupted =>
      'El registro necesario para deshacer la restauración interrumpida está dañado. Puede que tus datos estén restaurados en parte. Puedes conservar los datos como están; el registro dañado se aparta, no se borra.';

  @override
  String get restoreRecoveryUnsupported =>
      'La restauración interrumpida la registró otra versión de la app, y esta versión no puede deshacerla. Actualiza la app y vuelve a intentarlo, o conserva los datos como están; el registro se aparta, no se borra.';

  @override
  String get restoreRecoveryStorage =>
      'No se puede leer el almacenamiento de la app ahora. No se ha cambiado nada. Vuelve a intentarlo.';

  @override
  String get restoreRecoveryRetry => 'Reintentar';

  @override
  String get restoreRecoveryKeep => 'Conservar los datos actuales';

  @override
  String get restoreRecoveryKeepConfirm =>
      '¿Conservar tus datos como están ahora? La restauración interrumpida no se deshará.';

  @override
  String get restoreInProgress => 'Restaurando la copia…';

  @override
  String get widgetLatestTitle => 'Últimas noticias';

  @override
  String get widgetCategoryTitle => 'Categoría';

  @override
  String get widgetLatestEmpty => 'Aún no hay noticias';

  @override
  String get widgetCategoryEmpty => 'No hay noticias en esta categoría';

  @override
  String get widgetConfigTitle => 'Elige una categoría';

  @override
  String get widgetConfigPrompt => '¿Qué categoría debe mostrar este widget?';

  @override
  String get widgetConfigNoCategories =>
      'Aún no hay categorías. Abre la aplicación y carga tus feeds primero.';

  @override
  String get widgetConfigOk => 'Aceptar';
}
