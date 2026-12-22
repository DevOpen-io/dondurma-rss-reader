// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get appTitle => 'RSS Okuyucu';

  @override
  String get appName => 'Dondurma RSS Reader';

  @override
  String get feedsTab => 'Haberler';

  @override
  String get foldersTab => 'Kategoriler';

  @override
  String get bookmarksTab => 'Yer İşaretleri';

  @override
  String get settingsTab => 'Ayarlar';

  @override
  String get myFeeds => 'Kaynaklarım';

  @override
  String get searchFeeds => 'Haber kaynakları ara...';

  @override
  String get today => 'Bugün';

  @override
  String get yesterday => 'Dün';

  @override
  String get older => 'Daha eski';

  @override
  String get subscribedOnly => 'Yalnızca Abonelikler';

  @override
  String get noFeedsFound =>
      'Hiç haber kaynağı bulunamadı. + düğmesini kullanarak yeni bir kaynak ekleyin.';

  @override
  String noFeedsInCategory(String category) {
    return '$category kategorisinde hiç haber kaynağı bulunamadı.';
  }

  @override
  String get noFeedsMatchFilter => 'Mevcut filtrenize uygun haber kaynağı yok.';

  @override
  String get offlineBanner =>
      'Çevrimdışısınız — önbelleğe alınmış makaleleri gösteriyor.';

  @override
  String get loadMore => 'Daha fazla yükle';

  @override
  String get allCaughtUp => 'Tüm haberleri okudunuz ✓';

  @override
  String get noBookmarks => 'Henüz yer işaretli makale yok.';

  @override
  String get noFolders =>
      'Henüz kategori yok. Kaynaklarınızı düzenlemek için bir kategori ekleyin.';

  @override
  String get renameFolder => 'Kategoriyi Yeniden Adlandır';

  @override
  String get changeIcon => 'İkonu değiştir';

  @override
  String get emojiLabel => 'Emoji';

  @override
  String get folderName => 'Kategori Adı';

  @override
  String get deleteFolder => 'Kategoriyi Sil';

  @override
  String deleteFolderConfirm(String categoryName, int feedCount) {
    return '\"$categoryName\" kategorisini silmek istediğinizden emin misiniz?\n\nBu işlem, içindeki $feedCount RSS kaynağını kalıcı olarak aboneliklerinizden kaldıracak.';
  }

  @override
  String deleteEmptyFolderConfirm(String categoryName) {
    return 'Boş \"$categoryName\" kategorisi silinsin mi?';
  }

  @override
  String get deleteAll => 'Tümünü Sil';

  @override
  String get markAllAsRead => 'Tümünü Okundu İşaretle';

  @override
  String get markReadAll => 'Tüm makaleler';

  @override
  String get markReadOlderThanDay => '1 günden eskiler';

  @override
  String get markReadOlderThanWeek => '1 haftadan eskiler';

  @override
  String get markReadAction => 'Okundu işaretle';

  @override
  String get markReadOnScroll => 'Kaydırınca okundu işaretle';

  @override
  String get markReadOnScrollDesc =>
      'Listede kaydırıp geçtiğiniz makaleler okundu olur';

  @override
  String get editFeed => 'Kaynağı Düzenle';

  @override
  String get feedName => 'Kaynak Adı';

  @override
  String get feedUrl => 'Kaynak URL\'si';

  @override
  String get deleteFeed => 'Kaynağı Sil';

  @override
  String deleteFeedConfirm(String feedName) {
    return '\"$feedName\" kaynağını aboneliklerinizden tamamen kaldırmak istediğinizden emin misiniz?';
  }

  @override
  String get cancel => 'İptal';

  @override
  String get save => 'Kaydet';

  @override
  String get delete => 'Sil';

  @override
  String get reset => 'Sıfırla';

  @override
  String get addRssFeed => 'RSS Kaynağı Ekle';

  @override
  String get addFeedSubtitle =>
      'Abone olmak için site ya da kaynak (RSS) adresini yapıştırın';

  @override
  String get addingFeed => 'Ekleniyor…';

  @override
  String get feedUrlLabel => 'Kaynak URL\'si';

  @override
  String get feedUrlHint => 'örn. https://techcrunch.com/feed/';

  @override
  String get siteNameLabel => 'Site Adı';

  @override
  String get categoryOptional => 'Kategori (İsteğe Bağlı)';

  @override
  String get categoryHint => 'Teknoloji, Haber, vb.';

  @override
  String get pleaseEnterUrl => 'Lütfen bir URL girin';

  @override
  String get pleaseEnterValidUrl => 'Lütfen geçerli bir URL girin';

  @override
  String get pleaseEnterName => 'Lütfen bir ad girin';

  @override
  String get saveFeed => 'Kaynağı Kaydet';

  @override
  String get feedAlreadyExists => 'Bu kaynak zaten mevcut.';

  @override
  String get duplicateSubscription =>
      'Yinelenen abonelik — aynı kaynak zaten ekli.';

  @override
  String lastFetchFailed(Object error) {
    return 'Son yenileme başarısız: $error';
  }

  @override
  String get feedErrorNetwork => 'Bağlanılamadı';

  @override
  String get feedErrorGone => 'Kaynak bulunamadı';

  @override
  String get feedErrorBlocked => 'Site erişimi reddetti';

  @override
  String feedErrorServer(Object code) {
    return 'Sunucu hatası ($code)';
  }

  @override
  String get feedErrorNotFeed => 'Adres bir web sayfası, kaynak değil';

  @override
  String get feedErrorParse => 'Kaynak okunamadı';

  @override
  String get feedErrorUnknown => 'Yenilenemedi';

  @override
  String get feedEmpty => 'Bu kaynakta makale yok';

  @override
  String get categories => 'Kategoriler';

  @override
  String get allNews => 'Tüm Haberler';

  @override
  String get allArticles => 'Tüm Makaleler';

  @override
  String get semanticAncestorCategory => 'Seçili akışı içeren kategori';

  @override
  String get uncategorized => 'Kategorisiz';

  @override
  String get randomBlogs => 'Rastgele Bloglar';

  @override
  String get discover => 'Keşfet';

  @override
  String get suggestedFeeds => 'Önerilen Kaynaklar';

  @override
  String get whatIsRss => 'RSS Nedir?';

  @override
  String get all => 'Tümü';

  @override
  String get noFeedsInThisCategory => 'Bu kategoride kaynak yok';

  @override
  String get addSubscription => 'Abonelik Ekle';

  @override
  String addSubscriptionConfirm(String name) {
    return '\"$name\" kaynağını haber listenize eklemek ister misiniz?';
  }

  @override
  String get addSource => 'Abone Ol';

  @override
  String get subscribed => 'Abone Olundu';

  @override
  String get undo => 'Geri Al';

  @override
  String addedSubscription(String name) {
    return '$name aboneliğinize eklendi!';
  }

  @override
  String removedSubscription(String name) {
    return '$name aboneliklerinizden kaldırıldı.';
  }

  @override
  String get suggestedFeedsWarning =>
      'Uyarı: Bazı RSS kaynakları bozulmuş veya artık çalışmıyor olabilir.';

  @override
  String get errorLoadingSuggestedFeeds =>
      'Önerilen kaynaklar yüklenemedi. Lütfen daha sonra tekrar deneyin.';

  @override
  String get general => 'Genel';

  @override
  String get theme => 'Tema';

  @override
  String get language => 'Dil';

  @override
  String get changeAppLanguage => 'Uygulama dilini değiştirin';

  @override
  String get timeFormat => 'Saat biçimi';

  @override
  String get timeFormatSystem => 'Sistem varsayılanı';

  @override
  String get timeFormat12h => '12 saat';

  @override
  String get timeFormat24h => '24 saat';

  @override
  String get dataAndStorage => 'Veri ve Depolama';

  @override
  String get offlineCacheLimit => 'Önbellek Sınırı';

  @override
  String get none => 'Yok';

  @override
  String get autoRefreshFeeds => 'Otomatik Yenileme';

  @override
  String get thirtySeconds => '30 Saniye';

  @override
  String get oneMinute => '1 Dakika';

  @override
  String get fiveMinutes => '5 Dakika';

  @override
  String get clearCache => 'Önbelleği Temizle';

  @override
  String get clearCacheDesc =>
      'Alan açmak için geçici saklanan yazı metinlerini ve görselleri temizler. Yer imleri korunur. Önbellek sınırı sıfırın üstündeyse içerik bir sonraki yenilemede yeniden hazırlanabilir.';

  @override
  String get cacheClearedSuccess => 'Önbellek başarıyla temizlendi.';

  @override
  String get cacheClearFailed =>
      'Önbelleğin tamamı temizlenemedi. Lütfen tekrar deneyin.';

  @override
  String get syncBackground => 'Otomatik Senkronizasyon';

  @override
  String get syncBackgroundDesc =>
      'Yeni makaleleri uygulamada ve arka planda otomatik getir';

  @override
  String get exportSubscriptions => 'Abonelikleri Dışa Aktar (OPML)';

  @override
  String get exportSubscriptionsDesc => 'Kaynaklarınızı bir dosyaya yedekleyin';

  @override
  String get noSubscriptionsToExport => 'Dışa aktarılacak abonelik yok.';

  @override
  String get exportSuccess => 'Abonelikler başarıyla dışa aktarıldı.';

  @override
  String get exportFailed => 'Dışa aktarma başarısız. Lütfen tekrar deneyin.';

  @override
  String get importSubscriptions => 'Abonelikleri İçe Aktar (OPML)';

  @override
  String get importSubscriptionsDesc =>
      'Bir OPML dosyasından kaynakları geri yükleyin';

  @override
  String get exportBackup => 'Yedeği dışa aktar';

  @override
  String get exportBackupDesc =>
      'Kaynaklar, klasörler, ayarlar, yer imleri ve okundu işaretleri tek dosyada';

  @override
  String get restoreBackup => 'Yedeği geri yükle';

  @override
  String get restoreBackupDesc =>
      'Yedekteki kaynak, yer imi ve okundu işaretlerini ekler, ayarlarını uygular';

  @override
  String get restoreBackupConfirm =>
      'Yedekteki kaynaklar, klasörler, yer imleri ve okundu işaretleri mevcut verilerinize eklenir. Ayarlarınız yedektekilerle değiştirilir.';

  @override
  String get restoreAction => 'Geri yükle';

  @override
  String backupRestored(int feeds, int bookmarks) {
    return 'Yedek geri yüklendi · eklenen kaynak: $feeds, yer imi: $bookmarks';
  }

  @override
  String get backupInvalid => 'Bu dosya bir Dondurma yedeği değil.';

  @override
  String get backupTooNew =>
      'Bu yedek uygulamanın daha yeni bir sürümünden. Önce uygulamayı güncelleyin.';

  @override
  String get backupUnreadable => 'Dosya okunamadı. Yeniden seçmeyi deneyin.';

  @override
  String get backupTooLarge =>
      'Bu dosya bir Dondurma yedeği olamayacak kadar büyük.';

  @override
  String get restoreFailed =>
      'Yedek geri yüklenemedi. Bir kısmı uygulanmış olabilir.';

  @override
  String get noFeedsFoundOrCancelled =>
      'Kaynak bulunamadı veya içe aktarma iptal edildi.';

  @override
  String importedFeeds(int count) {
    return '$count yeni kaynak içe aktarıldı.';
  }

  @override
  String get allFeedsExist =>
      'Tüm kaynaklar zaten mevcut — içe aktarılacak yeni kaynak yok.';

  @override
  String get about => 'Hakkında';

  @override
  String get version => 'Sürüm';

  @override
  String get versionDesc => 'Dondurma RSS Reader güncel derlemesi';

  @override
  String get displayAndReadability => 'Görünüm ve Okunabilirlik';

  @override
  String get fontSize => 'Yazı Tipi Boyutu';

  @override
  String get fontSizeSmall => 'Küçük';

  @override
  String get fontSizeMedium => 'Orta';

  @override
  String get fontSizeLarge => 'Büyük';

  @override
  String get fontSizeXl => 'Çok Büyük';

  @override
  String get typeface => 'Makale yazı tipi';

  @override
  String get typefaceDefault => 'Uygulama yazı tipiyle aynı';

  @override
  String get typefaceMono => 'Aralıklı (Monospace)';

  @override
  String get appFont => 'Uygulama yazı tipi';

  @override
  String get appFontSystem => 'Sistem yazı tipi';

  @override
  String get lineSpacing => 'Satır Aralığı';

  @override
  String get lineSpacingTight => 'Dar';

  @override
  String get lineSpacingNormal => 'Normal';

  @override
  String get lineSpacingRelaxed => 'Geniş';

  @override
  String get readingWidth => 'Okuma Genişliği';

  @override
  String get readingWidthComfortable => 'Rahat';

  @override
  String get readingWidthExpanded => 'Genişletilmiş';

  @override
  String get readingWidthFull => 'Tam genişlik';

  @override
  String get articleListStyle => 'Makale Listesi';

  @override
  String get articleListCards => 'Kartlar';

  @override
  String get articleListRows => 'Liste';

  @override
  String get contentFiltering => 'İçerik Filtreleme';

  @override
  String get globalExcludedKeywords => 'Genel Hariç Tutulan Kelimeler';

  @override
  String get globalExcludedKeywordsDesc =>
      'Tüm kaynaklarda bu kelimeleri içeren makaleleri gizle';

  @override
  String get excludedKeywords => 'Hariç Tutulan Kelimeler';

  @override
  String get excludedKeywordsHint => 'örn. reklam, sponsor, spoiler';

  @override
  String get commaSeparated => 'Virgülle ayırın';

  @override
  String get addKeyword => 'Kelime Ekle';

  @override
  String get noKeywordsAdded => 'Henüz kelime eklenmedi.';

  @override
  String get openInBrowser => 'Tarayıcıda Aç';

  @override
  String get shareArticle => 'Makaleyi Paylaş';

  @override
  String get focusReadMode => 'Odaklanmış Okuma Modu';

  @override
  String get exitFocusMode => 'Odak Modundan Çık';

  @override
  String get readOnOriginalWebpage => 'Orijinal Web Sitesinde Oku';

  @override
  String get invalidUrlFormat => 'Geçersiz URL biçimi';

  @override
  String get close => 'Kapat';

  @override
  String get openImage => 'Görseli aç';

  @override
  String get openLink => 'Bağlantıyı aç';

  @override
  String get readAloud => 'Sesli oku';

  @override
  String get readingAloud => 'Sesli okunuyor';

  @override
  String get readingPaused => 'Okuma duraklatıldı';

  @override
  String get pauseReading => 'Duraklat';

  @override
  String get resumeReading => 'Sürdür';

  @override
  String get stopReading => 'Okumayı durdur';

  @override
  String get readAloudFailed => 'Makale sesli okunamadı.';

  @override
  String get readingLanguage => 'Okuma dili';

  @override
  String readingLanguageCurrent(String language) {
    return 'Okuma dili: $language';
  }

  @override
  String get readingLanguageAutomatic => 'Otomatik';

  @override
  String readingLanguageDetected(String language) {
    return 'Algılanan: $language';
  }

  @override
  String get openInExternalBrowser => 'Harici Tarayıcıda Aç';

  @override
  String get back => 'Geri';

  @override
  String get forward => 'İleri';

  @override
  String get refresh => 'Yenile';

  @override
  String refreshingFeeds(int completed, int total) {
    return 'Akışlar yenileniyor · $completed / $total';
  }

  @override
  String get updatedJustNow => 'Az önce güncellendi';

  @override
  String refreshSummaryFailed(int checked, int failed) {
    return '$checked kontrol edildi · $failed başarısız';
  }

  @override
  String refreshToastSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'RSS yenilendi: $count kaynak güncellendi',
      one: 'RSS yenilendi: 1 kaynak güncellendi',
    );
    return '$_temp0';
  }

  @override
  String refreshToastPartial(int successful, int failed, int skipped) {
    return 'RSS yenilendi: $successful başarılı, $failed başarısız, $skipped atlandı';
  }

  @override
  String refreshToastFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RSS kaynağı yenilenemedi',
      one: '1 RSS kaynağı yenilenemedi',
    );
    return '$_temp0';
  }

  @override
  String get refreshToastEmpty =>
      'Yenilenecek akış yok — önce bir kaynak ekleyin';

  @override
  String get brightness => 'Parlaklık';

  @override
  String get brightnessSystem => 'Sistem';

  @override
  String get brightnessLight => 'Açık';

  @override
  String get brightnessDark => 'Koyu';

  @override
  String get manageFeeds => 'Kaynakları Yönet';

  @override
  String get noFeedsSubscribed =>
      'Abone olunan kaynak yok.\nAna Ekrandan bir tane ekleyin.';

  @override
  String get removeFeed => 'Kaynağı Kaldır';

  @override
  String removeFeedConfirm(String name) {
    return '\"$name\" kaynağını takip etmeyi bırakmak istediğinizden emin misiniz?';
  }

  @override
  String get remove => 'Kaldır';

  @override
  String get addFolder => 'Kategori Ekle';

  @override
  String get newFolderName => 'Yeni Kategori Adı';

  @override
  String get folderAlreadyExists => 'Bu isimde bir kategori zaten mevcut.';

  @override
  String get pleaseEnterFolderName => 'Lütfen bir kategori adı girin';

  @override
  String get moveToFolder => 'Kategoriye Taşı';

  @override
  String get moveFeed => 'Kaynağı Taşı';

  @override
  String feedMovedToFolder(String feedName, String folderName) {
    return '\"$feedName\" \"$folderName\" kategorisine taşındı';
  }

  @override
  String get notifications => 'Bildirimler';

  @override
  String get enableNotifications => 'Bildirimleri Etkinleştir';

  @override
  String get enableNotificationsDesc => 'Yeni makaleler hakkında bildirim al';

  @override
  String get digestMode => 'Bildirim Modu';

  @override
  String get digestInstant => 'Anında';

  @override
  String get digestDaily => 'Günlük Özet';

  @override
  String get digestWeekly => 'Haftalık Özet';

  @override
  String get quietHours => 'Sessiz Saatler';

  @override
  String get quietHoursDesc => 'Bu saatlerde bildirimleri sessize al';

  @override
  String get quietHoursEnabled => 'Sessiz Saatleri Etkinleştir';

  @override
  String get quietHoursFrom => 'Başlangıç';

  @override
  String get quietHoursTo => 'Bitiş';

  @override
  String newArticlesNotification(int count) {
    return '$count yeni makale';
  }

  @override
  String get feedNotifications => 'Kaynak Bildirimleri';

  @override
  String get notificationsNotSupported =>
      'Bu platformda bildirimler desteklenmiyor';

  @override
  String get notificationsSupportedPlatforms =>
      'Desteklenen platformlar: Android, iOS';

  @override
  String get fullTextExtraction => 'Tam Metin Modu';

  @override
  String get fullTextExtractionDesc =>
      'Orijinal web sayfasından tam içeriği getir';

  @override
  String get fullTextLoading => 'Tam makale yükleniyor…';

  @override
  String get fullTextFailed =>
      'Tam içerik yüklenemedi. Akış özeti gösteriliyor.';

  @override
  String get feedHasFullArticle =>
      'Bu kaynak makalenin tamamını zaten veriyor.';

  @override
  String get fullTextToggle => 'Tam Metin';

  @override
  String get readingModeLabel => 'Okuma modu';

  @override
  String get modeShort => 'Özet';

  @override
  String get modeFull => 'Tam Makale';

  @override
  String get fullTextDefault => 'Varsayılan';

  @override
  String get fullTextOn => 'Açık';

  @override
  String get fullTextOff => 'Kapalı';

  @override
  String get refreshInterval => 'Yenileme sıklığı';

  @override
  String get refreshIntervalDefault => 'Varsayılan';

  @override
  String get refreshEveryHour => 'Saatte bir';

  @override
  String get refreshEvery6Hours => '6 saatte bir';

  @override
  String get refreshDaily => 'Günde bir';

  @override
  String get searchHistory => 'Arama Geçmişi';

  @override
  String get clearSearchHistory => 'Arama Geçmişini Temizle';

  @override
  String get clearSearchHistoryDesc =>
      'Kaydedilen tüm arama sorgularını kaldır';

  @override
  String get searchHistoryCleared => 'Arama geçmişi temizlendi.';

  @override
  String get recentSearches => 'Son Aramalar';

  @override
  String get factoryReset => 'Fabrika Ayarlarına Sıfırla';

  @override
  String get factoryResetDesc =>
      'Tüm verileri silin ve varsayılan ayarlara dönün';

  @override
  String get factoryResetConfirmTitle => 'Emin misiniz?';

  @override
  String get factoryResetConfirmDesc =>
      'Kaynakları ve klasörleri, yer imlerini kaydedilmiş metin ve görselleriyle birlikte, ayarları, geçmişi, bekleyen indirmeleri, widget ve bildirim içeriklerini ve uygulama içi tarayıcı oturumlarını kalıcı olarak siler — site oturumları kapanabilir. İşletim sistemi izinleri, widget yerleşimi, harici tarayıcı ve dışa aktarılmış dosyalar etkilenmez. Bu işlem geri alınamaz.';

  @override
  String get factoryResetSuccess => 'Tüm veri ve ayarlar silindi.';

  @override
  String get factoryResetPartialError =>
      'Sıfırlama tamamlandı ancak bazı çevrimdışı veriler silinemedi. Daha sonra otomatik olarak temizlenecek.';

  @override
  String get factoryResetNotStarted =>
      'Sıfırlama başlatılamadı. Hiçbir şey silinmedi; yeniden deneyin.';

  @override
  String get lifecycleProtectionUnavailable =>
      'Depolama koruması başlatılamadı. Yenileme ve çevrimdışı kaydetme düzelene kadar duraklatıldı; verileriniz değişmedi.';

  @override
  String get articleStatusReadyInCache => 'Önbellekte hazır';

  @override
  String get articleStatusSavedCopyReady => 'Kaydedilmiş kopya hazır';

  @override
  String get articleStatusTextSaved => 'Metin saklandı';

  @override
  String get articleStatusTextCached => 'Metin önbellekte';

  @override
  String get articleStatusSaveRequested => 'Saklama isteği';

  @override
  String get articleStatusCouldNotSave => 'Kaydedilemedi';

  @override
  String get articleStatusRssSaved => 'RSS metni saklandı';

  @override
  String get articleStatusSummaryOnlySaved => 'Yalnız kaynaktaki özet saklandı';

  @override
  String get articleStatusRssCached => 'RSS metni önbellekte';

  @override
  String get articleStatusReadableSession => 'Bu oturumda okunabilir';

  @override
  String get articleWaitUnmetered => 'Kotasız ağ bekleniyor';

  @override
  String articleWaitRetryEarliest(String time) {
    return 'En erken $time sonra';
  }

  @override
  String get articleWaitServer => 'Kaynak beklemesi';

  @override
  String get articleWaitUnavailable => 'Bazı içerik alınamadı';

  @override
  String articleImagesCount(int done, int total) {
    return 'Görseller $done/$total';
  }

  @override
  String get articleRetryMissing => 'Eksikleri yeniden dene';

  @override
  String get articleRetrySave => 'Kaydetmeyi yeniden dene';

  @override
  String get articleSavedCopyNotice =>
      'Kaydedilmiş kopya, güncel sürüm alınamadı';

  @override
  String get articleSavedDateUnknown => 'Kaydetme tarihi bilinmiyor';

  @override
  String get articleSessionOnlyNote =>
      'Mevcut metin yalnız bu oturumda; kalıcı yazım başarısız';

  @override
  String get articleArchiveMigrating =>
      'Çevrimdışı arşiv güncelleniyor. Kayıtlı makaleler bitince görünecek.';

  @override
  String get articleArchiveUnavailable =>
      'Çevrimdışı arşiv şu an açılamıyor. Kayıtlı makaleler silinmedi.';

  @override
  String get browserMode => 'Tarayıcı Modu';

  @override
  String get browserBuiltin => 'Dahili Tarayıcı';

  @override
  String get browserExternal => 'Harici Tarayıcı';

  @override
  String get browserSystem => 'Sistem Uygulama İçi Tarayıcı';

  @override
  String get browserSystemMobileOnly =>
      'Sistem uygulama içi tarayıcı yalnızca mobil cihazlarda (Android ve iOS) kullanılabilir';

  @override
  String get adBlocker => 'Reklam Engelleyici';

  @override
  String get adBlockerDesc =>
      'Uygulama içi tarayıcıda reklamları ve izleyicileri engelle';

  @override
  String get webviewDarkMode => 'Uygulama İçi Tarayıcı Karanlık Modu';

  @override
  String get webviewDarkModeDesc =>
      'Uygulama içindeki makalelerde karanlık modu uygula';

  @override
  String get semanticToggleRead => 'Okundu durumunu değiştir';

  @override
  String get semanticToggleBookmark => 'Yer işaretini değiştir';

  @override
  String get semanticMarkAsRead => 'Okundu olarak işaretle';

  @override
  String get semanticMarkAsUnread => 'Okunmadı olarak işaretle';

  @override
  String get semanticBookmark => 'Makaleyi yer işaretine ekle';

  @override
  String get semanticRemoveBookmark => 'Yer işaretini kaldır';

  @override
  String get removeBookmarkTitle => 'Yer işareti kaldırılsın mı?';

  @override
  String get removeBookmarkConfirm =>
      'Kalıcı koruma kalkar. Son kopya kaynakta artık bulunmayabilir; normal geçici veya ortak kopya kalabilir.';

  @override
  String get bookmarkRemoveFailed =>
      'Yer işareti kaldırılamadı. Lütfen tekrar deneyin.';

  @override
  String get semanticArticleRead => 'Okunmuş makale';

  @override
  String get semanticArticleUnread => 'Okunmamış makale';

  @override
  String semanticOpenArticle(String title) {
    return 'Makaleyi aç: $title';
  }

  @override
  String semanticSettingInfo(String setting) {
    return '$setting hakkında';
  }

  @override
  String get semanticFilterUnread => 'Okunmamış makaleleri filtrele';

  @override
  String get semanticShowAll => 'Tüm makaleleri göster';

  @override
  String get semanticOpenSearch => 'Aramayı aç';

  @override
  String get semanticCloseSearch => 'Aramayı kapat';

  @override
  String get semanticAddFeed => 'Yeni kaynak ekle';

  @override
  String get addFeedButton => 'Kaynak ekle';

  @override
  String get semanticOfflineCached => 'Çevrimdışı kullanılabilir';

  @override
  String get debugScreen => 'Hata Ayıklama Konsolu';

  @override
  String get debugScreenDesc => 'Dahili tanılama ve depolama metrikleri';

  @override
  String get syncStatus => 'Senkronizasyon Durumu';

  @override
  String get syncActive => 'Aktif';

  @override
  String get syncInactive => 'Pasif';

  @override
  String get syncInProgress => 'Senkronize ediliyor…';

  @override
  String get lastSyncTime => 'Son Senkronizasyon';

  @override
  String get lastSyncDuration => 'Senkronizasyon Süresi';

  @override
  String get noSyncYet => 'Henüz senkronize edilmedi';

  @override
  String get hiveStorage => 'Hive Depolama';

  @override
  String get settingsBoxSize => 'Ayarlar Kutusu';

  @override
  String get feedsBoxSize => 'Haberler Kutusu';

  @override
  String get bookmarksBoxSize => 'Yer İşaretleri Kutusu';

  @override
  String get dataSummary => 'Veri Özeti';

  @override
  String get totalArticlesCached => 'Önbellekteki Makaleler';

  @override
  String get readArticles => 'Okunan Makaleler';

  @override
  String get bookmarkedArticles => 'Yer İşaretli Makaleler';

  @override
  String get subscribedFeeds => 'Abone Olunan Kaynaklar';

  @override
  String get backgroundSync => 'Arka Plan Senkronizasyonu';

  @override
  String estimatedReadTime(int minutes) {
    return '$minutes dk okuma';
  }

  @override
  String get lessThanOneMinRead => '1 dk\'dan kısa okuma';

  @override
  String articlePosition(int current, int total) {
    return '$current / $total';
  }

  @override
  String get semanticNextArticle => 'Sonraki makale';

  @override
  String get semanticPreviousArticle => 'Önceki makale';

  @override
  String get semanticReadingProgress => 'Okuma ilerlemesi';

  @override
  String get whatIsRssTitle1 => 'Kişisel Gazeteniz';

  @override
  String get whatIsRssDesc1 =>
      'RSS\'i, size özel bir gazete dağıtım sistemi gibi düşünün. Her gün yeni makaleler olup olmadığını kontrol etmek için 10 farklı web sitesini dolaşmak yerine, bu uygulamaya sitenin \"RSS adresini\" verirsiniz.\n\nWeb sitesi yeni bir şey yayınladığında, buradaki akışınıza otomatik olarak ulaşır. Neyi göreceğinize karar veren algoritmalar yok, dikkat dağıtıcı unsurlar yok ve dolup taşan e-posta kutuları yok.';

  @override
  String get whatIsRssTitle2 => 'Yeni RSS akışları nasıl bulunur?';

  @override
  String get whatIsRssDesc2 =>
      'Akışları bulmak tahmin ettiğinizden daha kolaydır. İşte onları bulmanın en yaygın yolları:';

  @override
  String get whatIsRssMethod1Title => 'Simgeyi Arayın';

  @override
  String get whatIsRssMethod1Desc =>
      'Birçok blog ve haber sitesinin ana sayfasında veya alt bilgisinde belirli bir RSS simgesi bulunur.';

  @override
  String get whatIsRssMethod2Title => 'Kaynak Adresini Yapıştırın';

  @override
  String get whatIsRssMethod2Desc =>
      '\'Kaynak Ekle\' düğmesine dokunduğunuzda sitenin RSS adresini yapıştırın. Çoğu site, web adresinin sonuna /feed veya /rss ekler (örn. techcrunch.com/feed). Nereden başlayacağınızdan emin değilseniz Önerilen Kaynaklar bölümüne göz atın.';

  @override
  String get whatIsRssMethod3Title => 'Önerilen Akışları Kullanın';

  @override
  String get whatIsRssMethod3Desc =>
      'Nereden başlayacağınızdan emin değil misiniz? Kategoriye göre ayrılmış özel kürate edilmiş harika içerik listelerine göz atmak için menüdeki \'Önerilen Akışlar\' bölümünü inceleyin.';

  @override
  String get gotItLetsRead => 'Anladım, hadi okuyalım!';

  @override
  String get contactUs => 'Bize Ulaşın';

  @override
  String get contactUsDesc => 'Geri bildirim gönderin veya sorun bildirin';

  @override
  String get privacyPolicy => 'Gizlilik Politikası';

  @override
  String get privacyPolicyDesc => 'Verilerinizi nasıl işlediğimiz hakkında';

  @override
  String get termsOfService => 'Kullanım Koşulları';

  @override
  String get termsOfServiceDesc => 'Kullanım şartları ve koşulları';

  @override
  String get openSourceLicenses => 'Açık Kaynak Lisansları';

  @override
  String get openSourceLicensesDesc =>
      'Bu uygulamada kullanılan üçüncü taraf kütüphaneler';

  @override
  String get developerInfo => 'DevOpen tarafından geliştirildi';

  @override
  String get developerInfoDesc => 'Talha Aksoy & Eren Gün';

  @override
  String get tabGlobal => 'Global';

  @override
  String get tabTurkish => 'Türkçe';

  @override
  String get categoriesSheetTitle => 'Kategoriler';

  @override
  String get onboardingTitle => 'İlgi Alanlarını Seç';

  @override
  String get onboardingSubtitle =>
      'Takip etmek istediğin kategorileri seç. En popüler kaynakları sana ekleyelim.';

  @override
  String get onboardingContinue => 'Başlayalım';

  @override
  String get onboardingExploreHint =>
      'Önerilen Kaynaklar\'da istediğin zaman daha fazlasını keşfedebilirsin.';

  @override
  String get onboardingLoadError =>
      'Kategoriler yüklenemedi. Bağlantını kontrol edip tekrar dene.';

  @override
  String get onboardingSkip => 'Şimdilik atla';

  @override
  String get addCategoryEmptyHint =>
      'Kaynaklarınızı düzenlemek için bir kategori ekleyin.';

  @override
  String get siteNameHint => 'TechCrunch, BBC News…';

  @override
  String get folderNameHint => 'Teknoloji, Spor, Finans…';

  @override
  String get aboutApp => 'Uygulama Hakkında';

  @override
  String get lastUpdated => 'Son güncelleme: Haziran 2026';

  @override
  String get translateArticle => 'Makaleyi Çevir';

  @override
  String get translationSourceLang => 'Kaynak Dil';

  @override
  String get translationTargetLang => 'Hedef Dil';

  @override
  String get translationTranslate => 'Çevir';

  @override
  String get translationClear => 'Orijinali Göster';

  @override
  String get translationInProgress => 'Çeviriliyor…';

  @override
  String get translationError => 'Çeviri başarısız. Lütfen tekrar deneyin.';

  @override
  String get translationSwapLanguages => 'Dilleri değiştir';

  @override
  String get translationNeedsDownload => 'Çeviri için dil paketleri gerekiyor.';

  @override
  String get translationGoToDownload => 'Dil Paketlerini İndir';

  @override
  String get languagePacks => 'Dil Paketleri';

  @override
  String get languagePacksDesc => 'Cihazda çeviri modellerini yönet';

  @override
  String get languagePackDownload => 'İndir';

  @override
  String get languagePackDelete => 'Sil';

  @override
  String get languagePackRequired => 'Gerekli';

  @override
  String get languagePackDownloading => 'İndiriliyor…';

  @override
  String get languagePackCheckingStatus => 'Kontrol ediliyor…';

  @override
  String get bookmarksSwipeHint =>
      'Herhangi bir makaleyi sola kaydırarak buraya kaydedebilirsiniz.';

  @override
  String get readSwipeHint =>
      'İpucu: bir makaleyi sağa kaydırarak okundu veya okunmadı olarak işaretleyebilirsiniz.';

  @override
  String get retry => 'Tekrar Dene';

  @override
  String get feedAddError =>
      'Bu adreste bir kaynak bulunamadı. Adresi kontrol edin ya da sitenin ana sayfasını deneyin.';

  @override
  String get backupExported => 'Yedek dışa aktarıldı.';

  @override
  String get addFeedOffline => 'Çevrimdışısınız. Bağlanınca tekrar deneyin.';

  @override
  String get chooseFeed => 'Bir kaynak seçin';

  @override
  String get noLinkInShare =>
      'Paylaşılan metinde takip edilecek bir bağlantı yok.';

  @override
  String get keywordRulesHelp =>
      'Kelime ya da ifade tam kelimeyle eşleşir. Desen için /…/ yazın; yalnız başlıkta aramak için title: ile başlayın.';

  @override
  String get invalidKeywordRule => 'Bu desen geçerli değil.';

  @override
  String get keywordRuleInvalidStored =>
      'Bu kural uygulanamıyor. Düzenlemek için dokunun ya da kaldırın.';

  @override
  String get keywordRuleTooSlow =>
      'Bu desen çok uzun sürdü ve duraklatıldı. Sadeleştirmek için dokunun ya da kaldırın.';

  @override
  String get readKeywords => 'Otomatik okundu işaretle';

  @override
  String get readKeywordsDesc =>
      'Bunlarla eşleşen makaleler gelir gelmez okundu olur';

  @override
  String get onlyKeywords => 'Yalnız eşleşenleri göster';

  @override
  String get editTags => 'Etiketler';

  @override
  String get editTagsHint => 'etiketleri düzenle';

  @override
  String get addTagHint => 'Yeni etiket';

  @override
  String get tagsAll => 'Tümü';

  @override
  String get tagHint => 'Etiketlemek için bir yer imine basılı tutun';

  @override
  String get saveSearch => 'Aramayı kaydet';

  @override
  String get savedSearches => 'Kayıtlı aramalar';

  @override
  String get savedSearchName => 'Ad';

  @override
  String get searchSaved => 'Arama kaydedildi';

  @override
  String get saveToDevice => 'Cihaza kaydet';

  @override
  String get shareFile => 'Paylaş';

  @override
  String get rename => 'Yeniden adlandır';

  @override
  String get tagHintDesktop => 'Etiketlemek için bir yer imine sağ tıklayın';

  @override
  String get clearFilters => 'Tüm makaleleri göster';

  @override
  String get thirtyMinutes => '30 Dakika';

  @override
  String get semanticCategoryOptions => 'Kategori seçenekleri';

  @override
  String get filterSheetTitle => 'Filtrele';

  @override
  String get filterReadStatus => 'Okunma durumu';

  @override
  String get filterOptionUnread => 'Okunmamış';

  @override
  String get filterOptionRead => 'Okunmuş';

  @override
  String get filterApply => 'Filtrele';

  @override
  String get filterClear => 'Temizle';

  @override
  String get linkCopiedToClipboard => 'Bağlantı panoya kopyalandı';

  @override
  String get selectArticleToRead => 'Okumak için bir makale seçin';

  @override
  String get previousArticle => 'Önceki makale';

  @override
  String get nextArticle => 'Sonraki makale';

  @override
  String get searchArticles => 'Makalelerde ara';

  @override
  String get articles => 'Makaleler';

  @override
  String get refreshFeeds => 'Kaynakları yenile';

  @override
  String get legacyArchive => 'Eski arşiv';

  @override
  String get legacyArchiveDesc =>
      'Kaynak bazlı güncellemeden önce kaydedilmiş, kaynağı kanıtlanamayan kopyalar';

  @override
  String get legacyArchiveEmpty => 'Eski kopya yok.';

  @override
  String get legacyArchiveUnverified =>
      'Kaynak doğrulanmadı — kaydedildiği gibi gösterilir, hiçbir akış makalesine eşlenmez.';

  @override
  String get timeNow => 'şimdi';

  @override
  String timeMinutesShort(int count) {
    return '$count dk';
  }

  @override
  String timeHoursShort(int count) {
    return '$count sa';
  }

  @override
  String timeDaysShort(int count) {
    return '$count g';
  }

  @override
  String get swipeMarkedRead => 'Okundu olarak işaretlendi';

  @override
  String get swipeMarkedUnread => 'Okunmadı olarak işaretlendi';

  @override
  String get feedOptions => 'Kaynak seçenekleri';

  @override
  String get appIcon => 'Uygulama simgesi';

  @override
  String get appIconDefault => 'Klasik';

  @override
  String get appIconDisco => 'Disko';

  @override
  String get appIconMelting => 'Eriyen';

  @override
  String get appIconMidnight => 'Gece yarısı';

  @override
  String get appIconWinter => 'Kış';

  @override
  String get appIconSummer => 'Yaz';

  @override
  String get appIconBreakingNews => 'Son dakika';

  @override
  String get appIconPastel => 'Pastel';

  @override
  String get appIconRetro => 'Retro 8-bit';

  @override
  String get appIconChangeFailed => 'Uygulama simgesi değiştirilemedi';

  @override
  String get appIconNoteAndroid =>
      'Simge, uygulamadan çıkınca değişir; ana ekranda görünmesi biraz sürebilir.';

  @override
  String get appIconNoteMacos =>
      'Uygulama açıkken Dock simgesini değiştirir. Finder klasik simgeyi gösterir.';

  @override
  String get restoreRecoveryTitle => 'Bir yedek geri yükleme yarıda kaldı';

  @override
  String get restoreRecoveryFailed =>
      'Uygulama yarıda kalan bir yedek geri yüklemesini geri almayı tamamlayamadı. Verileriniz olduğu gibi duruyor ve bu çözülene kadar hiçbir şey değiştirilmiyor. Cihazda yer azsa biraz yer açıp tekrar deneyin.';

  @override
  String get restoreRecoveryCorrupted =>
      'Yarıda kalan geri yüklemeyi geri almak için gereken kayıt bozuk. Verileriniz kısmen geri yüklenmiş olabilir. Verileri şimdiki hâliyle tutabilirsiniz; bozuk kayıt silinmez, bir kenara ayrılır.';

  @override
  String get restoreRecoveryUnsupported =>
      'Yarıda kalan geri yükleme uygulamanın başka bir sürümü tarafından kaydedilmiş; bu sürüm onu geri alamıyor. Uygulamayı güncelleyip tekrar deneyin ya da verileri şimdiki hâliyle tutun; kayıt silinmez, bir kenara ayrılır.';

  @override
  String get restoreRecoveryStorage =>
      'Uygulamanın depolaması şu anda okunamıyor. Hiçbir şey değiştirilmedi. Tekrar deneyin.';

  @override
  String get restoreRecoveryRetry => 'Tekrar dene';

  @override
  String get restoreRecoveryKeep => 'Mevcut verileri koru';

  @override
  String get restoreRecoveryKeepConfirm =>
      'Verileriniz şimdiki hâliyle kalsın mı? Yarıda kalan geri yükleme geri alınmayacak.';

  @override
  String get restoreInProgress => 'Yedek geri yükleniyor…';

  @override
  String get widgetLatestTitle => 'Son Eklenenler';

  @override
  String get widgetCategoryTitle => 'Kategori';

  @override
  String get widgetLatestEmpty => 'Henüz haber yok';

  @override
  String get widgetCategoryEmpty => 'Bu kategoride haber yok';

  @override
  String get widgetConfigTitle => 'Kategori seç';

  @override
  String get widgetConfigPrompt => 'Bu widget hangi kategoriyi göstersin?';

  @override
  String get widgetConfigNoCategories =>
      'Henüz kategori yok. Önce uygulamayı açıp feedleri yükleyin.';

  @override
  String get widgetConfigOk => 'Tamam';
}
