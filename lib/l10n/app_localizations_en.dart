// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'RSS Reader';

  @override
  String get appName => 'Dondurma RSS Reader';

  @override
  String get feedsTab => 'Feeds';

  @override
  String get foldersTab => 'Categories';

  @override
  String get bookmarksTab => 'Bookmarks';

  @override
  String get settingsTab => 'Settings';

  @override
  String get myFeeds => 'My Feeds';

  @override
  String get searchFeeds => 'Search feeds...';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get older => 'Older';

  @override
  String get subscribedOnly => 'Subscribed Only';

  @override
  String get noFeedsFound =>
      'No feeds found. Add a new feed using the + button.';

  @override
  String noFeedsInCategory(String category) {
    return 'No feeds found in $category.';
  }

  @override
  String get noFeedsMatchFilter => 'No feeds match your current filter.';

  @override
  String get offlineBanner => 'You\'re offline — showing cached articles.';

  @override
  String get loadMore => 'Load more';

  @override
  String get allCaughtUp => 'You\'re all caught up ✓';

  @override
  String get noBookmarks => 'No bookmarked articles yet.';

  @override
  String get noFolders =>
      'No categories yet. Add a category to organize your feeds.';

  @override
  String get renameFolder => 'Rename Category';

  @override
  String get changeIcon => 'Change icon';

  @override
  String get emojiLabel => 'Emoji';

  @override
  String get folderName => 'Category Name';

  @override
  String get deleteFolder => 'Delete Category';

  @override
  String deleteFolderConfirm(String categoryName, int feedCount) {
    String _temp0 = intl.Intl.pluralLogic(
      feedCount,
      locale: localeName,
      other:
          'This will permanently remove all $feedCount RSS feeds inside it from your subscriptions.',
      one:
          'This will permanently remove the 1 RSS feed inside it from your subscriptions.',
    );
    return 'Are you sure you want to delete the category \"$categoryName\"?\n\n$_temp0';
  }

  @override
  String deleteEmptyFolderConfirm(String categoryName) {
    return 'Delete the empty category \"$categoryName\"?';
  }

  @override
  String get deleteAll => 'Delete All';

  @override
  String get markAllAsRead => 'Mark All as Read';

  @override
  String get markReadAll => 'All articles';

  @override
  String get markReadOlderThanDay => 'Older than a day';

  @override
  String get markReadOlderThanWeek => 'Older than a week';

  @override
  String get markReadAction => 'Mark as read';

  @override
  String get markReadOnScroll => 'Mark as read on scroll';

  @override
  String get markReadOnScrollDesc =>
      'Articles you scroll past in the list are marked as read';

  @override
  String get editFeed => 'Edit Feed';

  @override
  String get feedName => 'Feed Name';

  @override
  String get feedUrl => 'Feed URL';

  @override
  String get deleteFeed => 'Delete Feed';

  @override
  String deleteFeedConfirm(String feedName) {
    return 'Are you sure you want to completely remove \"$feedName\" from your subscriptions?';
  }

  @override
  String get cancel => 'Cancel';

  @override
  String get save => 'Save';

  @override
  String get delete => 'Delete';

  @override
  String get reset => 'Reset';

  @override
  String get addRssFeed => 'Add RSS Feed';

  @override
  String get addFeedSubtitle => 'Paste a site or feed address to subscribe';

  @override
  String get addingFeed => 'Adding…';

  @override
  String get feedUrlLabel => 'Feed URL';

  @override
  String get feedUrlHint => 'e.g. https://techcrunch.com/feed/';

  @override
  String get siteNameLabel => 'Site Name';

  @override
  String get categoryOptional => 'Category (Optional)';

  @override
  String get categoryHint => 'Technology, News, etc.';

  @override
  String get pleaseEnterUrl => 'Please enter a URL';

  @override
  String get pleaseEnterValidUrl => 'Please enter a valid URL';

  @override
  String get pleaseEnterName => 'Please enter a name';

  @override
  String get saveFeed => 'Save Feed';

  @override
  String get feedAlreadyExists => 'Feed already exists.';

  @override
  String get duplicateSubscription =>
      'Duplicate subscription — same feed is already added.';

  @override
  String lastFetchFailed(Object error) {
    return 'Last refresh failed: $error';
  }

  @override
  String get feedErrorNetwork => 'Couldn\'t connect';

  @override
  String get feedErrorGone => 'Feed not found';

  @override
  String get feedErrorBlocked => 'The site refused access';

  @override
  String feedErrorServer(Object code) {
    return 'Server error ($code)';
  }

  @override
  String get feedErrorNotFeed => 'The address is a web page, not a feed';

  @override
  String get feedErrorParse => 'The feed couldn\'t be read';

  @override
  String get feedErrorUnknown => 'Couldn\'t refresh';

  @override
  String get feedEmpty => 'No articles in this feed';

  @override
  String get categories => 'Categories';

  @override
  String get allNews => 'All News';

  @override
  String get allArticles => 'All Articles';

  @override
  String get semanticAncestorCategory => 'Contains the selected feed';

  @override
  String get uncategorized => 'Uncategorized';

  @override
  String get randomBlogs => 'Random Blogs';

  @override
  String get discover => 'Discover';

  @override
  String get suggestedFeeds => 'Suggested Feeds';

  @override
  String get whatIsRss => 'What is RSS?';

  @override
  String get all => 'All';

  @override
  String get noFeedsInThisCategory => 'No feeds in this category';

  @override
  String get addSubscription => 'Add Subscription';

  @override
  String addSubscriptionConfirm(String name) {
    return 'Do you want to add \"$name\" to your feed list?';
  }

  @override
  String get addSource => 'Subscribe';

  @override
  String get subscribed => 'Subscribed';

  @override
  String get undo => 'Undo';

  @override
  String addedSubscription(String name) {
    return 'Added $name to your subscriptions!';
  }

  @override
  String removedSubscription(String name) {
    return 'Removed $name from your subscriptions.';
  }

  @override
  String get suggestedFeedsWarning =>
      'Warning: Some RSS sources may be broken or no longer work.';

  @override
  String get errorLoadingSuggestedFeeds =>
      'Could not load suggested feeds. Please try again later.';

  @override
  String get general => 'General';

  @override
  String get theme => 'Theme';

  @override
  String get language => 'Language';

  @override
  String get changeAppLanguage => 'Change the app language';

  @override
  String get timeFormat => 'Time format';

  @override
  String get timeFormatSystem => 'System default';

  @override
  String get timeFormat12h => '12-hour';

  @override
  String get timeFormat24h => '24-hour';

  @override
  String get dataAndStorage => 'Data & Storage';

  @override
  String get offlineCacheLimit => 'Offline Cache Limit';

  @override
  String get none => 'None';

  @override
  String get autoRefreshFeeds => 'Auto Refresh Feeds';

  @override
  String get thirtySeconds => '30 Seconds';

  @override
  String get oneMinute => '1 Minute';

  @override
  String get fiveMinutes => '5 Minutes';

  @override
  String get clearCache => 'Clear Cache';

  @override
  String get clearCacheDesc =>
      'Clears temporarily stored article text and media to free up space. Bookmarks are kept. If the cache limit stays above zero, content may be prepared again on the next refresh.';

  @override
  String get cacheClearedSuccess => 'Cache cleared successfully.';

  @override
  String get cacheClearFailed =>
      'Couldn\'t clear the whole cache. Please try again.';

  @override
  String get syncBackground => 'Automatic Sync';

  @override
  String get syncBackgroundDesc =>
      'Automatically fetch new articles in the app and in the background';

  @override
  String get exportSubscriptions => 'Export Subscriptions (OPML)';

  @override
  String get exportSubscriptionsDesc => 'Backup your feeds to a file';

  @override
  String get noSubscriptionsToExport => 'No subscriptions to export.';

  @override
  String get exportSuccess => 'Subscriptions exported successfully.';

  @override
  String get exportFailed => 'Export failed. Please try again.';

  @override
  String get importSubscriptions => 'Import Subscriptions (OPML)';

  @override
  String get importSubscriptionsDesc => 'Restore feeds from an OPML file';

  @override
  String get exportBackup => 'Export backup';

  @override
  String get exportBackupDesc =>
      'Feeds, folders, settings, bookmarks and read marks in one file';

  @override
  String get restoreBackup => 'Restore backup';

  @override
  String get restoreBackupDesc =>
      'Adds a backup\'s feeds, bookmarks and read marks and uses its settings';

  @override
  String get restoreBackupConfirm =>
      'Feeds, folders, bookmarks and read marks from the backup are added to what you have. Your settings are replaced by the backup\'s.';

  @override
  String get restoreAction => 'Restore';

  @override
  String backupRestored(int feeds, int bookmarks) {
    return 'Backup restored · feeds added: $feeds, bookmarks added: $bookmarks';
  }

  @override
  String get backupInvalid => 'This file is not a Dondurma backup.';

  @override
  String get backupTooNew =>
      'This backup comes from a newer version of the app. Update the app first.';

  @override
  String get backupUnreadable =>
      'The file could not be read. Try picking it again.';

  @override
  String get backupTooLarge =>
      'This file is too large to be a Dondurma backup.';

  @override
  String get restoreFailed =>
      'Couldn\'t restore the backup. Some of it may already be in place.';

  @override
  String get noFeedsFoundOrCancelled =>
      'No feeds found or import was cancelled.';

  @override
  String importedFeeds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 's',
      one: '',
    );
    return 'Imported $count new feed$_temp0.';
  }

  @override
  String get allFeedsExist => 'All feeds already exist — nothing new imported.';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get versionDesc => 'Current build of Dondurma RSS Reader';

  @override
  String get displayAndReadability => 'Display & Readability';

  @override
  String get fontSize => 'Font Size';

  @override
  String get fontSizeSmall => 'Small';

  @override
  String get fontSizeMedium => 'Medium';

  @override
  String get fontSizeLarge => 'Large';

  @override
  String get fontSizeXl => 'Extra Large';

  @override
  String get typeface => 'Article typeface';

  @override
  String get typefaceDefault => 'Same as app font';

  @override
  String get typefaceMono => 'Monospace';

  @override
  String get appFont => 'App font';

  @override
  String get appFontSystem => 'System font';

  @override
  String get lineSpacing => 'Line Spacing';

  @override
  String get lineSpacingTight => 'Tight';

  @override
  String get lineSpacingNormal => 'Normal';

  @override
  String get lineSpacingRelaxed => 'Relaxed';

  @override
  String get readingWidth => 'Reading Width';

  @override
  String get readingWidthComfortable => 'Comfortable';

  @override
  String get readingWidthExpanded => 'Expanded';

  @override
  String get readingWidthFull => 'Full width';

  @override
  String get articleListStyle => 'Article List';

  @override
  String get articleListCards => 'Cards';

  @override
  String get articleListRows => 'List';

  @override
  String get contentFiltering => 'Content Filtering';

  @override
  String get globalExcludedKeywords => 'Global Excluded Keywords';

  @override
  String get globalExcludedKeywordsDesc =>
      'Hide articles containing these words across all feeds';

  @override
  String get excludedKeywords => 'Excluded Keywords';

  @override
  String get excludedKeywordsHint => 'e.g. ad, sponsor, spoiler';

  @override
  String get commaSeparated => 'Comma separated';

  @override
  String get addKeyword => 'Add Keyword';

  @override
  String get noKeywordsAdded => 'No keywords added yet.';

  @override
  String get openInBrowser => 'Open in Browser';

  @override
  String get shareArticle => 'Share Article';

  @override
  String get focusReadMode => 'Focus Read Mode';

  @override
  String get exitFocusMode => 'Exit Focus Mode';

  @override
  String get readOnOriginalWebpage => 'Read on Original Webpage';

  @override
  String get invalidUrlFormat => 'Invalid URL format';

  @override
  String get close => 'Close';

  @override
  String get openImage => 'Open image';

  @override
  String get openLink => 'Open link';

  @override
  String get readAloud => 'Read aloud';

  @override
  String get readingAloud => 'Reading aloud';

  @override
  String get readingPaused => 'Reading paused';

  @override
  String get pauseReading => 'Pause';

  @override
  String get resumeReading => 'Resume';

  @override
  String get stopReading => 'Stop reading';

  @override
  String get readAloudFailed => 'Couldn\'t read the article aloud.';

  @override
  String get readingLanguage => 'Reading language';

  @override
  String readingLanguageCurrent(String language) {
    return 'Reading language: $language';
  }

  @override
  String get readingLanguageAutomatic => 'Automatic';

  @override
  String readingLanguageDetected(String language) {
    return 'Detected: $language';
  }

  @override
  String get openInExternalBrowser => 'Open in External Browser';

  @override
  String get back => 'Back';

  @override
  String get forward => 'Forward';

  @override
  String get refresh => 'Refresh';

  @override
  String refreshingFeeds(int completed, int total) {
    return 'Refreshing feeds · $completed / $total';
  }

  @override
  String get updatedJustNow => 'Updated just now';

  @override
  String refreshSummaryFailed(int checked, int failed) {
    return '$checked checked · $failed failed';
  }

  @override
  String refreshToastSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'RSS updated: $count sources refreshed',
      one: 'RSS updated: 1 source refreshed',
    );
    return '$_temp0';
  }

  @override
  String refreshToastPartial(int successful, int failed, int skipped) {
    return 'RSS updated: $successful successful, $failed failed, $skipped skipped';
  }

  @override
  String refreshToastFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Could not refresh $count RSS sources',
      one: 'Could not refresh 1 RSS source',
    );
    return '$_temp0';
  }

  @override
  String get refreshToastEmpty => 'No feeds to refresh — add a source first';

  @override
  String get brightness => 'Brightness';

  @override
  String get brightnessSystem => 'System';

  @override
  String get brightnessLight => 'Light';

  @override
  String get brightnessDark => 'Dark';

  @override
  String get manageFeeds => 'Manage Feeds';

  @override
  String get noFeedsSubscribed =>
      'No feeds subscribed.\nAdd one from the Home Screen.';

  @override
  String get removeFeed => 'Remove Feed';

  @override
  String removeFeedConfirm(String name) {
    return 'Are you sure you want to stop following \"$name\"?';
  }

  @override
  String get remove => 'Remove';

  @override
  String get addFolder => 'Add Category';

  @override
  String get newFolderName => 'New Category Name';

  @override
  String get folderAlreadyExists => 'A category with this name already exists.';

  @override
  String get pleaseEnterFolderName => 'Please enter a category name';

  @override
  String get moveToFolder => 'Move to Category';

  @override
  String get moveFeed => 'Move Feed';

  @override
  String feedMovedToFolder(String feedName, String folderName) {
    return '\"$feedName\" moved to \"$folderName\" category';
  }

  @override
  String get notifications => 'Notifications';

  @override
  String get enableNotifications => 'Enable Notifications';

  @override
  String get enableNotificationsDesc => 'Get notified about new articles';

  @override
  String get digestMode => 'Notification Mode';

  @override
  String get digestInstant => 'Instant';

  @override
  String get digestDaily => 'Daily Summary';

  @override
  String get digestWeekly => 'Weekly Summary';

  @override
  String get quietHours => 'Quiet Hours';

  @override
  String get quietHoursDesc => 'Mute notifications during these hours';

  @override
  String get quietHoursEnabled => 'Enable Quiet Hours';

  @override
  String get quietHoursFrom => 'From';

  @override
  String get quietHoursTo => 'To';

  @override
  String newArticlesNotification(int count) {
    return '$count new articles';
  }

  @override
  String get feedNotifications => 'Feed Notifications';

  @override
  String get notificationsNotSupported =>
      'Notifications are not supported on this platform';

  @override
  String get notificationsSupportedPlatforms =>
      'Supported platforms: Android, iOS';

  @override
  String get fullTextExtraction => 'Full-Text Mode';

  @override
  String get fullTextExtractionDesc =>
      'Fetch full content from the original webpage';

  @override
  String get fullTextLoading => 'Loading full article…';

  @override
  String get fullTextFailed =>
      'Could not load full content. Showing feed excerpt.';

  @override
  String get feedHasFullArticle =>
      'This feed already includes the full article.';

  @override
  String get fullTextToggle => 'Full-Text';

  @override
  String get readingModeLabel => 'Reading mode';

  @override
  String get modeShort => 'Summary';

  @override
  String get modeFull => 'Full Article';

  @override
  String get fullTextDefault => 'Default';

  @override
  String get fullTextOn => 'On';

  @override
  String get fullTextOff => 'Off';

  @override
  String get refreshInterval => 'Refresh interval';

  @override
  String get refreshIntervalDefault => 'App default';

  @override
  String get refreshEveryHour => 'Every hour';

  @override
  String get refreshEvery6Hours => 'Every 6 hours';

  @override
  String get refreshDaily => 'Once a day';

  @override
  String get searchHistory => 'Search History';

  @override
  String get clearSearchHistory => 'Clear Search History';

  @override
  String get clearSearchHistoryDesc => 'Remove all saved search queries';

  @override
  String get searchHistoryCleared => 'Search history cleared.';

  @override
  String get recentSearches => 'Recent Searches';

  @override
  String get factoryReset => 'Factory Reset';

  @override
  String get factoryResetDesc => 'Erase all data and restore default settings';

  @override
  String get factoryResetConfirmTitle => 'Are you sure?';

  @override
  String get factoryResetConfirmDesc =>
      'Permanently erases feeds and folders, bookmarks with their saved text and images, settings, history, pending downloads, widget and notification content, and in-app browser sessions — site logins may be signed out. Operating-system permissions, widget placement, the external browser, and exported files are not affected. This cannot be undone.';

  @override
  String get factoryResetSuccess => 'All data and settings have been erased.';

  @override
  String get factoryResetPartialError =>
      'Reset completed, but some offline data could not be erased. It will be cleaned up automatically later.';

  @override
  String get factoryResetNotStarted =>
      'Couldn\'t start the reset. Nothing was deleted; try again.';

  @override
  String get lifecycleProtectionUnavailable =>
      'Storage protection couldn\'t start. Refreshing and offline saving are paused until it recovers; your data is unchanged.';

  @override
  String get articleStatusReadyInCache => 'Ready in cache';

  @override
  String get articleStatusSavedCopyReady => 'Saved copy ready';

  @override
  String get articleStatusTextSaved => 'Text saved';

  @override
  String get articleStatusTextCached => 'Text cached';

  @override
  String get articleStatusSaveRequested => 'Save requested';

  @override
  String get articleStatusCouldNotSave => 'Could not save';

  @override
  String get articleStatusRssSaved => 'RSS text saved';

  @override
  String get articleStatusSummaryOnlySaved => 'Only the feed summary is saved';

  @override
  String get articleStatusRssCached => 'RSS text cached';

  @override
  String get articleStatusReadableSession => 'Readable in this session';

  @override
  String get articleWaitUnmetered => 'Waiting for unmetered network';

  @override
  String articleWaitRetryEarliest(String time) {
    return 'Retry allowed earliest at $time';
  }

  @override
  String get articleWaitServer => 'Waiting on the source';

  @override
  String get articleWaitUnavailable => 'Some content unavailable';

  @override
  String articleImagesCount(int done, int total) {
    return 'Images $done/$total';
  }

  @override
  String get articleRetryMissing => 'Retry missing parts';

  @override
  String get articleRetrySave => 'Retry save';

  @override
  String get articleSavedCopyNotice =>
      'Saved copy — the current version could not be fetched';

  @override
  String get articleSavedDateUnknown => 'Save date unknown';

  @override
  String get articleSessionOnlyNote =>
      'Current text is only readable in this session; the persistent save failed';

  @override
  String get articleArchiveMigrating =>
      'Offline library is being upgraded. Saved articles will appear when it finishes.';

  @override
  String get articleArchiveUnavailable =>
      'The offline library cannot be opened right now. Saved articles were not deleted.';

  @override
  String get browserMode => 'Browser Mode';

  @override
  String get browserBuiltin => 'Built-in Browser';

  @override
  String get browserExternal => 'External Browser';

  @override
  String get browserSystem => 'System In-App Browser';

  @override
  String get browserSystemMobileOnly =>
      'System In-App Browser is only available on mobile devices (Android & iOS)';

  @override
  String get adBlocker => 'Ad Blocker';

  @override
  String get adBlockerDesc => 'Block ads and trackers in the in-app browser';

  @override
  String get webviewDarkMode => 'In-App Browser Dark Mode';

  @override
  String get webviewDarkModeDesc =>
      'Apply dark mode to articles viewed inside the app';

  @override
  String get semanticToggleRead => 'Toggle read status';

  @override
  String get semanticToggleBookmark => 'Toggle bookmark';

  @override
  String get semanticMarkAsRead => 'Mark as read';

  @override
  String get semanticMarkAsUnread => 'Mark as unread';

  @override
  String get semanticBookmark => 'Bookmark article';

  @override
  String get semanticRemoveBookmark => 'Remove bookmark';

  @override
  String get removeBookmarkTitle => 'Remove bookmark?';

  @override
  String get removeBookmarkConfirm =>
      'Permanent protection will be removed. The last copy may no longer be available from the source; a normal temporary or shared copy may remain.';

  @override
  String get bookmarkRemoveFailed =>
      'Couldn\'t remove the bookmark. Please try again.';

  @override
  String get semanticArticleRead => 'Read article';

  @override
  String get semanticArticleUnread => 'Unread article';

  @override
  String semanticOpenArticle(String title) {
    return 'Open article: $title';
  }

  @override
  String semanticSettingInfo(String setting) {
    return 'About $setting';
  }

  @override
  String get semanticFilterUnread => 'Filter unread articles';

  @override
  String get semanticShowAll => 'Show all articles';

  @override
  String get semanticOpenSearch => 'Open search';

  @override
  String get semanticCloseSearch => 'Close search';

  @override
  String get semanticAddFeed => 'Add new feed';

  @override
  String get addFeedButton => 'Add feed';

  @override
  String get semanticOfflineCached => 'Available offline';

  @override
  String get debugScreen => 'Debug Console';

  @override
  String get debugScreenDesc => 'Internal diagnostics and storage metrics';

  @override
  String get syncStatus => 'Sync Status';

  @override
  String get syncActive => 'Active';

  @override
  String get syncInactive => 'Inactive';

  @override
  String get syncInProgress => 'Syncing…';

  @override
  String get lastSyncTime => 'Last Sync';

  @override
  String get lastSyncDuration => 'Sync Duration';

  @override
  String get noSyncYet => 'No sync yet';

  @override
  String get hiveStorage => 'Hive Storage';

  @override
  String get settingsBoxSize => 'Settings Box';

  @override
  String get feedsBoxSize => 'Feeds Box';

  @override
  String get bookmarksBoxSize => 'Bookmarks Box';

  @override
  String get dataSummary => 'Data Summary';

  @override
  String get totalArticlesCached => 'Cached Articles';

  @override
  String get readArticles => 'Read Articles';

  @override
  String get bookmarkedArticles => 'Bookmarked Articles';

  @override
  String get subscribedFeeds => 'Subscribed Feeds';

  @override
  String get backgroundSync => 'Background Sync';

  @override
  String estimatedReadTime(int minutes) {
    return '$minutes min read';
  }

  @override
  String get lessThanOneMinRead => 'Less than 1 min read';

  @override
  String articlePosition(int current, int total) {
    return '$current of $total';
  }

  @override
  String get semanticNextArticle => 'Next article';

  @override
  String get semanticPreviousArticle => 'Previous article';

  @override
  String get semanticReadingProgress => 'Reading progress';

  @override
  String get whatIsRssTitle1 => 'Your Personal Newspaper';

  @override
  String get whatIsRssDesc1 =>
      'Think of RSS like a personalized newspaper delivery system. Instead of visiting 10 different websites every day to check for new articles, you just give this app the website\'s \"RSS address\".\n\nWhenever the website publishes something new, it automatically arrives here in your feed. No algorithms deciding what you see, no distractions, and no overflowing email inboxes.';

  @override
  String get whatIsRssTitle2 => 'How to find new RSS feeds?';

  @override
  String get whatIsRssDesc2 =>
      'Finding feeds is easier than you might think. Here are the most common ways to find them:';

  @override
  String get whatIsRssMethod1Title => 'Look for the Icon';

  @override
  String get whatIsRssMethod1Desc =>
      'Many blogs and news sites have a specific RSS icon on their homepage or in their footer.';

  @override
  String get whatIsRssMethod2Title => 'Paste the Feed Address';

  @override
  String get whatIsRssMethod2Desc =>
      'When you tap \'Add Feed\', paste the site\'s RSS address. Most sites use their web address plus /feed or /rss (like techcrunch.com/feed). Not sure where to start? Browse Suggested Feeds instead.';

  @override
  String get whatIsRssMethod3Title => 'Use Suggested Feeds';

  @override
  String get whatIsRssMethod3Desc =>
      'Not sure where to start? Check out our \'Suggested Feeds\' section in the menu to browse curated lists of great content separated by category.';

  @override
  String get gotItLetsRead => 'Got it, let\'s read!';

  @override
  String get contactUs => 'Contact Us';

  @override
  String get contactUsDesc => 'Send us feedback or report an issue';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get privacyPolicyDesc => 'How we handle your data';

  @override
  String get termsOfService => 'Terms of Service';

  @override
  String get termsOfServiceDesc => 'Usage terms and conditions';

  @override
  String get openSourceLicenses => 'Open Source Licenses';

  @override
  String get openSourceLicensesDesc => 'Third-party libraries used in this app';

  @override
  String get developerInfo => 'Developed by DevOpen';

  @override
  String get developerInfoDesc => 'Talha Aksoy & Eren Gün';

  @override
  String get tabGlobal => 'Global';

  @override
  String get tabTurkish => 'Turkish';

  @override
  String get categoriesSheetTitle => 'Categories';

  @override
  String get onboardingTitle => 'Pick Your Interests';

  @override
  String get onboardingSubtitle =>
      'Choose the categories you want to follow. We\'ll add the top feeds to get you started.';

  @override
  String get onboardingContinue => 'Get Started';

  @override
  String get onboardingExploreHint =>
      'You can discover more sources anytime in Suggested Feeds.';

  @override
  String get onboardingLoadError =>
      'Couldn\'t load categories. Check your connection and try again.';

  @override
  String get onboardingSkip => 'Skip for now';

  @override
  String get addCategoryEmptyHint => 'Add a category to organize your feeds.';

  @override
  String get siteNameHint => 'TechCrunch, BBC News…';

  @override
  String get folderNameHint => 'Tech, Sports, Finance…';

  @override
  String get aboutApp => 'About App';

  @override
  String get lastUpdated => 'Last updated: June 2026';

  @override
  String get translateArticle => 'Translate Article';

  @override
  String get translationSourceLang => 'From';

  @override
  String get translationTargetLang => 'To';

  @override
  String get translationTranslate => 'Translate';

  @override
  String get translationClear => 'Show Original';

  @override
  String get translationInProgress => 'Translating…';

  @override
  String get translationError => 'Translation failed. Please try again.';

  @override
  String get translationSwapLanguages => 'Swap languages';

  @override
  String get translationNeedsDownload =>
      'Language packs required to translate.';

  @override
  String get translationGoToDownload => 'Download Language Packs';

  @override
  String get languagePacks => 'Language Packs';

  @override
  String get languagePacksDesc => 'Manage on-device translation models';

  @override
  String get languagePackDownload => 'Download';

  @override
  String get languagePackDelete => 'Delete';

  @override
  String get languagePackRequired => 'Required';

  @override
  String get languagePackDownloading => 'Downloading…';

  @override
  String get languagePackCheckingStatus => 'Checking…';

  @override
  String get bookmarksSwipeHint => 'Swipe left on any article to save it here.';

  @override
  String get readSwipeHint =>
      'Tip: swipe an article right to mark it as read or unread.';

  @override
  String get retry => 'Try Again';

  @override
  String get feedAddError =>
      'Couldn\'t find a feed at this address. Check the URL, or try the site\'s home page.';

  @override
  String get backupExported => 'Backup exported.';

  @override
  String get addFeedOffline =>
      'You\'re offline. Try again when you\'re connected.';

  @override
  String get chooseFeed => 'Choose a feed';

  @override
  String get noLinkInShare => 'The shared text has no link to follow.';

  @override
  String get keywordRulesHelp =>
      'A word or phrase matches whole words. Write /…/ for a pattern; start with title: to check titles only.';

  @override
  String get invalidKeywordRule => 'This pattern is not valid.';

  @override
  String get keywordRuleInvalidStored =>
      'This rule can\'t be applied. Tap to edit it, or remove it.';

  @override
  String get keywordRuleTooSlow =>
      'This pattern took too long and is paused. Tap to simplify it, or remove it.';

  @override
  String get readKeywords => 'Mark read automatically';

  @override
  String get readKeywordsDesc =>
      'Articles matching these are marked read as they arrive';

  @override
  String get onlyKeywords => 'Only show matching';

  @override
  String get editTags => 'Tags';

  @override
  String get editTagsHint => 'edit tags';

  @override
  String get addTagHint => 'New tag';

  @override
  String get tagsAll => 'All';

  @override
  String get tagHint => 'Long-press a bookmark to tag it';

  @override
  String get saveSearch => 'Save search';

  @override
  String get savedSearches => 'Saved searches';

  @override
  String get savedSearchName => 'Name';

  @override
  String get searchSaved => 'Search saved';

  @override
  String get saveToDevice => 'Save to device';

  @override
  String get shareFile => 'Share';

  @override
  String get rename => 'Rename';

  @override
  String get tagHintDesktop => 'Right-click a bookmark to tag it';

  @override
  String get clearFilters => 'Show all articles';

  @override
  String get thirtyMinutes => '30 Minutes';

  @override
  String get semanticCategoryOptions => 'Category options';

  @override
  String get filterSheetTitle => 'Filter';

  @override
  String get filterReadStatus => 'Read status';

  @override
  String get filterOptionUnread => 'Unread';

  @override
  String get filterOptionRead => 'Read';

  @override
  String get filterApply => 'Apply filters';

  @override
  String get filterClear => 'Clear filters';

  @override
  String get linkCopiedToClipboard => 'Link copied to clipboard';

  @override
  String get selectArticleToRead => 'Select an article to read';

  @override
  String get previousArticle => 'Previous article';

  @override
  String get nextArticle => 'Next article';

  @override
  String get searchArticles => 'Search articles';

  @override
  String get articles => 'Articles';

  @override
  String get refreshFeeds => 'Refresh feeds';

  @override
  String get legacyArchive => 'Legacy archive';

  @override
  String get legacyArchiveDesc =>
      'Copies saved before the per-source update whose source could not be proven';

  @override
  String get legacyArchiveEmpty => 'No legacy copies.';

  @override
  String get legacyArchiveUnverified =>
      'Source unverified — shown as it was saved, never matched to a feed article.';

  @override
  String get timeNow => 'now';

  @override
  String timeMinutesShort(int count) {
    return '${count}m';
  }

  @override
  String timeHoursShort(int count) {
    return '${count}h';
  }

  @override
  String timeDaysShort(int count) {
    return '${count}d';
  }

  @override
  String get swipeMarkedRead => 'Marked as read';

  @override
  String get swipeMarkedUnread => 'Marked as unread';

  @override
  String get feedOptions => 'Feed options';

  @override
  String get appIcon => 'App icon';

  @override
  String get appIconDefault => 'Classic';

  @override
  String get appIconDisco => 'Disco';

  @override
  String get appIconMelting => 'Melting';

  @override
  String get appIconMidnight => 'Midnight';

  @override
  String get appIconWinter => 'Winter';

  @override
  String get appIconSummer => 'Summer';

  @override
  String get appIconBreakingNews => 'Breaking news';

  @override
  String get appIconPastel => 'Pastel';

  @override
  String get appIconRetro => 'Retro 8-bit';

  @override
  String get appIconChangeFailed => 'Couldn\'t change the app icon';

  @override
  String get appIconNoteAndroid =>
      'The icon changes after you leave the app; your home screen may take a moment to show it.';

  @override
  String get appIconNoteMacos =>
      'Changes the Dock icon while the app is open. Finder keeps the classic icon.';

  @override
  String get restoreRecoveryTitle => 'A backup restore was interrupted';

  @override
  String get restoreRecoveryFailed =>
      'The app could not finish undoing an interrupted backup restore. Your data stays as it is and nothing is changed until this is resolved. If the device is low on storage, free some space, then try again.';

  @override
  String get restoreRecoveryCorrupted =>
      'The record needed to undo an interrupted backup restore is damaged. Your data may be partly restored. You can keep the data as it is now; the damaged record is set aside, not deleted.';

  @override
  String get restoreRecoveryUnsupported =>
      'An interrupted backup restore was recorded by a different version of the app, so this version cannot undo it. Update the app and try again, or keep the data as it is now; the record is set aside, not deleted.';

  @override
  String get restoreRecoveryStorage =>
      'The app\'s storage cannot be read right now. Nothing has been changed. Try again.';

  @override
  String get restoreRecoveryRetry => 'Try again';

  @override
  String get restoreRecoveryKeep => 'Keep current data';

  @override
  String get restoreRecoveryKeepConfirm =>
      'Keep your data as it is now? The interrupted restore will not be undone.';

  @override
  String get restoreInProgress => 'Restoring backup…';

  @override
  String get widgetLatestTitle => 'Latest news';

  @override
  String get widgetCategoryTitle => 'Category';

  @override
  String get widgetLatestEmpty => 'No news yet';

  @override
  String get widgetCategoryEmpty => 'No news in this category';

  @override
  String get widgetConfigTitle => 'Choose a category';

  @override
  String get widgetConfigPrompt => 'Which category should this widget show?';

  @override
  String get widgetConfigNoCategories =>
      'No categories yet. Open the app and load your feeds first.';

  @override
  String get widgetConfigOk => 'OK';
}
