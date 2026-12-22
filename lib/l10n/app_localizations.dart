import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_tr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es'),
    Locale('tr'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'RSS Reader'**
  String get appTitle;

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Dondurma RSS Reader'**
  String get appName;

  /// No description provided for @feedsTab.
  ///
  /// In en, this message translates to:
  /// **'Feeds'**
  String get feedsTab;

  /// No description provided for @foldersTab.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get foldersTab;

  /// No description provided for @bookmarksTab.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get bookmarksTab;

  /// No description provided for @settingsTab.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTab;

  /// No description provided for @myFeeds.
  ///
  /// In en, this message translates to:
  /// **'My Feeds'**
  String get myFeeds;

  /// No description provided for @searchFeeds.
  ///
  /// In en, this message translates to:
  /// **'Search feeds...'**
  String get searchFeeds;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @older.
  ///
  /// In en, this message translates to:
  /// **'Older'**
  String get older;

  /// No description provided for @subscribedOnly.
  ///
  /// In en, this message translates to:
  /// **'Subscribed Only'**
  String get subscribedOnly;

  /// No description provided for @noFeedsFound.
  ///
  /// In en, this message translates to:
  /// **'No feeds found. Add a new feed using the + button.'**
  String get noFeedsFound;

  /// No description provided for @noFeedsInCategory.
  ///
  /// In en, this message translates to:
  /// **'No feeds found in {category}.'**
  String noFeedsInCategory(String category);

  /// No description provided for @noFeedsMatchFilter.
  ///
  /// In en, this message translates to:
  /// **'No feeds match your current filter.'**
  String get noFeedsMatchFilter;

  /// No description provided for @offlineBanner.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — showing cached articles.'**
  String get offlineBanner;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @allCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'You\'re all caught up ✓'**
  String get allCaughtUp;

  /// No description provided for @noBookmarks.
  ///
  /// In en, this message translates to:
  /// **'No bookmarked articles yet.'**
  String get noBookmarks;

  /// No description provided for @noFolders.
  ///
  /// In en, this message translates to:
  /// **'No categories yet. Add a category to organize your feeds.'**
  String get noFolders;

  /// No description provided for @renameFolder.
  ///
  /// In en, this message translates to:
  /// **'Rename Category'**
  String get renameFolder;

  /// No description provided for @changeIcon.
  ///
  /// In en, this message translates to:
  /// **'Change icon'**
  String get changeIcon;

  /// No description provided for @emojiLabel.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get emojiLabel;

  /// No description provided for @folderName.
  ///
  /// In en, this message translates to:
  /// **'Category Name'**
  String get folderName;

  /// No description provided for @deleteFolder.
  ///
  /// In en, this message translates to:
  /// **'Delete Category'**
  String get deleteFolder;

  /// No description provided for @deleteFolderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete the category \"{categoryName}\"?\n\n{feedCount, plural, =1{This will permanently remove the 1 RSS feed inside it from your subscriptions.} other{This will permanently remove all {feedCount} RSS feeds inside it from your subscriptions.}}'**
  String deleteFolderConfirm(String categoryName, int feedCount);

  /// No description provided for @deleteEmptyFolderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete the empty category \"{categoryName}\"?'**
  String deleteEmptyFolderConfirm(String categoryName);

  /// No description provided for @deleteAll.
  ///
  /// In en, this message translates to:
  /// **'Delete All'**
  String get deleteAll;

  /// No description provided for @markAllAsRead.
  ///
  /// In en, this message translates to:
  /// **'Mark All as Read'**
  String get markAllAsRead;

  /// No description provided for @markReadAll.
  ///
  /// In en, this message translates to:
  /// **'All articles'**
  String get markReadAll;

  /// No description provided for @markReadOlderThanDay.
  ///
  /// In en, this message translates to:
  /// **'Older than a day'**
  String get markReadOlderThanDay;

  /// No description provided for @markReadOlderThanWeek.
  ///
  /// In en, this message translates to:
  /// **'Older than a week'**
  String get markReadOlderThanWeek;

  /// No description provided for @markReadAction.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get markReadAction;

  /// No description provided for @markReadOnScroll.
  ///
  /// In en, this message translates to:
  /// **'Mark as read on scroll'**
  String get markReadOnScroll;

  /// No description provided for @markReadOnScrollDesc.
  ///
  /// In en, this message translates to:
  /// **'Articles you scroll past in the list are marked as read'**
  String get markReadOnScrollDesc;

  /// No description provided for @editFeed.
  ///
  /// In en, this message translates to:
  /// **'Edit Feed'**
  String get editFeed;

  /// No description provided for @feedName.
  ///
  /// In en, this message translates to:
  /// **'Feed Name'**
  String get feedName;

  /// No description provided for @feedUrl.
  ///
  /// In en, this message translates to:
  /// **'Feed URL'**
  String get feedUrl;

  /// No description provided for @deleteFeed.
  ///
  /// In en, this message translates to:
  /// **'Delete Feed'**
  String get deleteFeed;

  /// No description provided for @deleteFeedConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to completely remove \"{feedName}\" from your subscriptions?'**
  String deleteFeedConfirm(String feedName);

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @addRssFeed.
  ///
  /// In en, this message translates to:
  /// **'Add RSS Feed'**
  String get addRssFeed;

  /// No description provided for @addFeedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Paste a site or feed address to subscribe'**
  String get addFeedSubtitle;

  /// No description provided for @addingFeed.
  ///
  /// In en, this message translates to:
  /// **'Adding…'**
  String get addingFeed;

  /// No description provided for @feedUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Feed URL'**
  String get feedUrlLabel;

  /// No description provided for @feedUrlHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. https://techcrunch.com/feed/'**
  String get feedUrlHint;

  /// No description provided for @siteNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Site Name'**
  String get siteNameLabel;

  /// No description provided for @categoryOptional.
  ///
  /// In en, this message translates to:
  /// **'Category (Optional)'**
  String get categoryOptional;

  /// No description provided for @categoryHint.
  ///
  /// In en, this message translates to:
  /// **'Technology, News, etc.'**
  String get categoryHint;

  /// No description provided for @pleaseEnterUrl.
  ///
  /// In en, this message translates to:
  /// **'Please enter a URL'**
  String get pleaseEnterUrl;

  /// No description provided for @pleaseEnterValidUrl.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid URL'**
  String get pleaseEnterValidUrl;

  /// No description provided for @pleaseEnterName.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get pleaseEnterName;

  /// No description provided for @saveFeed.
  ///
  /// In en, this message translates to:
  /// **'Save Feed'**
  String get saveFeed;

  /// No description provided for @feedAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'Feed already exists.'**
  String get feedAlreadyExists;

  /// No description provided for @duplicateSubscription.
  ///
  /// In en, this message translates to:
  /// **'Duplicate subscription — same feed is already added.'**
  String get duplicateSubscription;

  /// No description provided for @lastFetchFailed.
  ///
  /// In en, this message translates to:
  /// **'Last refresh failed: {error}'**
  String lastFetchFailed(Object error);

  /// No description provided for @feedErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t connect'**
  String get feedErrorNetwork;

  /// No description provided for @feedErrorGone.
  ///
  /// In en, this message translates to:
  /// **'Feed not found'**
  String get feedErrorGone;

  /// No description provided for @feedErrorBlocked.
  ///
  /// In en, this message translates to:
  /// **'The site refused access'**
  String get feedErrorBlocked;

  /// No description provided for @feedErrorServer.
  ///
  /// In en, this message translates to:
  /// **'Server error ({code})'**
  String feedErrorServer(Object code);

  /// No description provided for @feedErrorNotFeed.
  ///
  /// In en, this message translates to:
  /// **'The address is a web page, not a feed'**
  String get feedErrorNotFeed;

  /// No description provided for @feedErrorParse.
  ///
  /// In en, this message translates to:
  /// **'The feed couldn\'t be read'**
  String get feedErrorParse;

  /// No description provided for @feedErrorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh'**
  String get feedErrorUnknown;

  /// No description provided for @feedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No articles in this feed'**
  String get feedEmpty;

  /// No description provided for @categories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get categories;

  /// No description provided for @allNews.
  ///
  /// In en, this message translates to:
  /// **'All News'**
  String get allNews;

  /// No description provided for @allArticles.
  ///
  /// In en, this message translates to:
  /// **'All Articles'**
  String get allArticles;

  /// No description provided for @semanticAncestorCategory.
  ///
  /// In en, this message translates to:
  /// **'Contains the selected feed'**
  String get semanticAncestorCategory;

  /// No description provided for @uncategorized.
  ///
  /// In en, this message translates to:
  /// **'Uncategorized'**
  String get uncategorized;

  /// No description provided for @randomBlogs.
  ///
  /// In en, this message translates to:
  /// **'Random Blogs'**
  String get randomBlogs;

  /// No description provided for @discover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get discover;

  /// No description provided for @suggestedFeeds.
  ///
  /// In en, this message translates to:
  /// **'Suggested Feeds'**
  String get suggestedFeeds;

  /// Label for the What is RSS section in the drawer
  ///
  /// In en, this message translates to:
  /// **'What is RSS?'**
  String get whatIsRss;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @noFeedsInThisCategory.
  ///
  /// In en, this message translates to:
  /// **'No feeds in this category'**
  String get noFeedsInThisCategory;

  /// No description provided for @addSubscription.
  ///
  /// In en, this message translates to:
  /// **'Add Subscription'**
  String get addSubscription;

  /// No description provided for @addSubscriptionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Do you want to add \"{name}\" to your feed list?'**
  String addSubscriptionConfirm(String name);

  /// No description provided for @addSource.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get addSource;

  /// No description provided for @subscribed.
  ///
  /// In en, this message translates to:
  /// **'Subscribed'**
  String get subscribed;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @addedSubscription.
  ///
  /// In en, this message translates to:
  /// **'Added {name} to your subscriptions!'**
  String addedSubscription(String name);

  /// No description provided for @removedSubscription.
  ///
  /// In en, this message translates to:
  /// **'Removed {name} from your subscriptions.'**
  String removedSubscription(String name);

  /// No description provided for @suggestedFeedsWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning: Some RSS sources may be broken or no longer work.'**
  String get suggestedFeedsWarning;

  /// No description provided for @errorLoadingSuggestedFeeds.
  ///
  /// In en, this message translates to:
  /// **'Could not load suggested feeds. Please try again later.'**
  String get errorLoadingSuggestedFeeds;

  /// No description provided for @general.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get general;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @changeAppLanguage.
  ///
  /// In en, this message translates to:
  /// **'Change the app language'**
  String get changeAppLanguage;

  /// No description provided for @timeFormat.
  ///
  /// In en, this message translates to:
  /// **'Time format'**
  String get timeFormat;

  /// No description provided for @timeFormatSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get timeFormatSystem;

  /// No description provided for @timeFormat12h.
  ///
  /// In en, this message translates to:
  /// **'12-hour'**
  String get timeFormat12h;

  /// No description provided for @timeFormat24h.
  ///
  /// In en, this message translates to:
  /// **'24-hour'**
  String get timeFormat24h;

  /// No description provided for @dataAndStorage.
  ///
  /// In en, this message translates to:
  /// **'Data & Storage'**
  String get dataAndStorage;

  /// No description provided for @offlineCacheLimit.
  ///
  /// In en, this message translates to:
  /// **'Offline Cache Limit'**
  String get offlineCacheLimit;

  /// No description provided for @none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none;

  /// No description provided for @autoRefreshFeeds.
  ///
  /// In en, this message translates to:
  /// **'Auto Refresh Feeds'**
  String get autoRefreshFeeds;

  /// No description provided for @thirtySeconds.
  ///
  /// In en, this message translates to:
  /// **'30 Seconds'**
  String get thirtySeconds;

  /// No description provided for @oneMinute.
  ///
  /// In en, this message translates to:
  /// **'1 Minute'**
  String get oneMinute;

  /// No description provided for @fiveMinutes.
  ///
  /// In en, this message translates to:
  /// **'5 Minutes'**
  String get fiveMinutes;

  /// No description provided for @clearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear Cache'**
  String get clearCache;

  /// No description provided for @clearCacheDesc.
  ///
  /// In en, this message translates to:
  /// **'Clears temporarily stored article text and media to free up space. Bookmarks are kept. If the cache limit stays above zero, content may be prepared again on the next refresh.'**
  String get clearCacheDesc;

  /// No description provided for @cacheClearedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared successfully.'**
  String get cacheClearedSuccess;

  /// No description provided for @cacheClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear the whole cache. Please try again.'**
  String get cacheClearFailed;

  /// No description provided for @syncBackground.
  ///
  /// In en, this message translates to:
  /// **'Automatic Sync'**
  String get syncBackground;

  /// No description provided for @syncBackgroundDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically fetch new articles in the app and in the background'**
  String get syncBackgroundDesc;

  /// No description provided for @exportSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Export Subscriptions (OPML)'**
  String get exportSubscriptions;

  /// No description provided for @exportSubscriptionsDesc.
  ///
  /// In en, this message translates to:
  /// **'Backup your feeds to a file'**
  String get exportSubscriptionsDesc;

  /// No description provided for @noSubscriptionsToExport.
  ///
  /// In en, this message translates to:
  /// **'No subscriptions to export.'**
  String get noSubscriptionsToExport;

  /// No description provided for @exportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions exported successfully.'**
  String get exportSuccess;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed. Please try again.'**
  String get exportFailed;

  /// No description provided for @importSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Import Subscriptions (OPML)'**
  String get importSubscriptions;

  /// No description provided for @importSubscriptionsDesc.
  ///
  /// In en, this message translates to:
  /// **'Restore feeds from an OPML file'**
  String get importSubscriptionsDesc;

  /// No description provided for @exportBackup.
  ///
  /// In en, this message translates to:
  /// **'Export backup'**
  String get exportBackup;

  /// No description provided for @exportBackupDesc.
  ///
  /// In en, this message translates to:
  /// **'Feeds, folders, settings, bookmarks and read marks in one file'**
  String get exportBackupDesc;

  /// No description provided for @restoreBackup.
  ///
  /// In en, this message translates to:
  /// **'Restore backup'**
  String get restoreBackup;

  /// No description provided for @restoreBackupDesc.
  ///
  /// In en, this message translates to:
  /// **'Adds a backup\'s feeds, bookmarks and read marks and uses its settings'**
  String get restoreBackupDesc;

  /// No description provided for @restoreBackupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Feeds, folders, bookmarks and read marks from the backup are added to what you have. Your settings are replaced by the backup\'s.'**
  String get restoreBackupConfirm;

  /// No description provided for @restoreAction.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreAction;

  /// No description provided for @backupRestored.
  ///
  /// In en, this message translates to:
  /// **'Backup restored · feeds added: {feeds}, bookmarks added: {bookmarks}'**
  String backupRestored(int feeds, int bookmarks);

  /// No description provided for @backupInvalid.
  ///
  /// In en, this message translates to:
  /// **'This file is not a Dondurma backup.'**
  String get backupInvalid;

  /// No description provided for @backupTooNew.
  ///
  /// In en, this message translates to:
  /// **'This backup comes from a newer version of the app. Update the app first.'**
  String get backupTooNew;

  /// No description provided for @backupUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The file could not be read. Try picking it again.'**
  String get backupUnreadable;

  /// No description provided for @backupTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is too large to be a Dondurma backup.'**
  String get backupTooLarge;

  /// No description provided for @restoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore the backup. Some of it may already be in place.'**
  String get restoreFailed;

  /// No description provided for @noFeedsFoundOrCancelled.
  ///
  /// In en, this message translates to:
  /// **'No feeds found or import was cancelled.'**
  String get noFeedsFoundOrCancelled;

  /// No description provided for @importedFeeds.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} new feed{count, plural, =1{} other{s}}.'**
  String importedFeeds(int count);

  /// No description provided for @allFeedsExist.
  ///
  /// In en, this message translates to:
  /// **'All feeds already exist — nothing new imported.'**
  String get allFeedsExist;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @versionDesc.
  ///
  /// In en, this message translates to:
  /// **'Current build of Dondurma RSS Reader'**
  String get versionDesc;

  /// No description provided for @displayAndReadability.
  ///
  /// In en, this message translates to:
  /// **'Display & Readability'**
  String get displayAndReadability;

  /// No description provided for @fontSize.
  ///
  /// In en, this message translates to:
  /// **'Font Size'**
  String get fontSize;

  /// No description provided for @fontSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get fontSizeSmall;

  /// No description provided for @fontSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get fontSizeMedium;

  /// No description provided for @fontSizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get fontSizeLarge;

  /// No description provided for @fontSizeXl.
  ///
  /// In en, this message translates to:
  /// **'Extra Large'**
  String get fontSizeXl;

  /// No description provided for @typeface.
  ///
  /// In en, this message translates to:
  /// **'Article typeface'**
  String get typeface;

  /// No description provided for @typefaceDefault.
  ///
  /// In en, this message translates to:
  /// **'Same as app font'**
  String get typefaceDefault;

  /// No description provided for @typefaceMono.
  ///
  /// In en, this message translates to:
  /// **'Monospace'**
  String get typefaceMono;

  /// No description provided for @appFont.
  ///
  /// In en, this message translates to:
  /// **'App font'**
  String get appFont;

  /// No description provided for @appFontSystem.
  ///
  /// In en, this message translates to:
  /// **'System font'**
  String get appFontSystem;

  /// No description provided for @lineSpacing.
  ///
  /// In en, this message translates to:
  /// **'Line Spacing'**
  String get lineSpacing;

  /// No description provided for @lineSpacingTight.
  ///
  /// In en, this message translates to:
  /// **'Tight'**
  String get lineSpacingTight;

  /// No description provided for @lineSpacingNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get lineSpacingNormal;

  /// No description provided for @lineSpacingRelaxed.
  ///
  /// In en, this message translates to:
  /// **'Relaxed'**
  String get lineSpacingRelaxed;

  /// No description provided for @readingWidth.
  ///
  /// In en, this message translates to:
  /// **'Reading Width'**
  String get readingWidth;

  /// No description provided for @readingWidthComfortable.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get readingWidthComfortable;

  /// No description provided for @readingWidthExpanded.
  ///
  /// In en, this message translates to:
  /// **'Expanded'**
  String get readingWidthExpanded;

  /// No description provided for @readingWidthFull.
  ///
  /// In en, this message translates to:
  /// **'Full width'**
  String get readingWidthFull;

  /// No description provided for @articleListStyle.
  ///
  /// In en, this message translates to:
  /// **'Article List'**
  String get articleListStyle;

  /// No description provided for @articleListCards.
  ///
  /// In en, this message translates to:
  /// **'Cards'**
  String get articleListCards;

  /// No description provided for @articleListRows.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get articleListRows;

  /// No description provided for @contentFiltering.
  ///
  /// In en, this message translates to:
  /// **'Content Filtering'**
  String get contentFiltering;

  /// No description provided for @globalExcludedKeywords.
  ///
  /// In en, this message translates to:
  /// **'Global Excluded Keywords'**
  String get globalExcludedKeywords;

  /// No description provided for @globalExcludedKeywordsDesc.
  ///
  /// In en, this message translates to:
  /// **'Hide articles containing these words across all feeds'**
  String get globalExcludedKeywordsDesc;

  /// No description provided for @excludedKeywords.
  ///
  /// In en, this message translates to:
  /// **'Excluded Keywords'**
  String get excludedKeywords;

  /// No description provided for @excludedKeywordsHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. ad, sponsor, spoiler'**
  String get excludedKeywordsHint;

  /// No description provided for @commaSeparated.
  ///
  /// In en, this message translates to:
  /// **'Comma separated'**
  String get commaSeparated;

  /// No description provided for @addKeyword.
  ///
  /// In en, this message translates to:
  /// **'Add Keyword'**
  String get addKeyword;

  /// No description provided for @noKeywordsAdded.
  ///
  /// In en, this message translates to:
  /// **'No keywords added yet.'**
  String get noKeywordsAdded;

  /// No description provided for @openInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in Browser'**
  String get openInBrowser;

  /// No description provided for @shareArticle.
  ///
  /// In en, this message translates to:
  /// **'Share Article'**
  String get shareArticle;

  /// No description provided for @focusReadMode.
  ///
  /// In en, this message translates to:
  /// **'Focus Read Mode'**
  String get focusReadMode;

  /// No description provided for @exitFocusMode.
  ///
  /// In en, this message translates to:
  /// **'Exit Focus Mode'**
  String get exitFocusMode;

  /// No description provided for @readOnOriginalWebpage.
  ///
  /// In en, this message translates to:
  /// **'Read on Original Webpage'**
  String get readOnOriginalWebpage;

  /// No description provided for @invalidUrlFormat.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL format'**
  String get invalidUrlFormat;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @openImage.
  ///
  /// In en, this message translates to:
  /// **'Open image'**
  String get openImage;

  /// No description provided for @openLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get openLink;

  /// No description provided for @readAloud.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get readAloud;

  /// No description provided for @readingAloud.
  ///
  /// In en, this message translates to:
  /// **'Reading aloud'**
  String get readingAloud;

  /// No description provided for @readingPaused.
  ///
  /// In en, this message translates to:
  /// **'Reading paused'**
  String get readingPaused;

  /// No description provided for @pauseReading.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pauseReading;

  /// No description provided for @resumeReading.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resumeReading;

  /// No description provided for @stopReading.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get stopReading;

  /// No description provided for @readAloudFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the article aloud.'**
  String get readAloudFailed;

  /// No description provided for @readingLanguage.
  ///
  /// In en, this message translates to:
  /// **'Reading language'**
  String get readingLanguage;

  /// No description provided for @readingLanguageCurrent.
  ///
  /// In en, this message translates to:
  /// **'Reading language: {language}'**
  String readingLanguageCurrent(String language);

  /// No description provided for @readingLanguageAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get readingLanguageAutomatic;

  /// No description provided for @readingLanguageDetected.
  ///
  /// In en, this message translates to:
  /// **'Detected: {language}'**
  String readingLanguageDetected(String language);

  /// No description provided for @openInExternalBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in External Browser'**
  String get openInExternalBrowser;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @forward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get forward;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @refreshingFeeds.
  ///
  /// In en, this message translates to:
  /// **'Refreshing feeds · {completed} / {total}'**
  String refreshingFeeds(int completed, int total);

  /// No description provided for @updatedJustNow.
  ///
  /// In en, this message translates to:
  /// **'Updated just now'**
  String get updatedJustNow;

  /// No description provided for @refreshSummaryFailed.
  ///
  /// In en, this message translates to:
  /// **'{checked} checked · {failed} failed'**
  String refreshSummaryFailed(int checked, int failed);

  /// No description provided for @refreshToastSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{RSS updated: 1 source refreshed} other{RSS updated: {count} sources refreshed}}'**
  String refreshToastSuccess(int count);

  /// No description provided for @refreshToastPartial.
  ///
  /// In en, this message translates to:
  /// **'RSS updated: {successful} successful, {failed} failed, {skipped} skipped'**
  String refreshToastPartial(int successful, int failed, int skipped);

  /// No description provided for @refreshToastFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Could not refresh 1 RSS source} other{Could not refresh {count} RSS sources}}'**
  String refreshToastFailed(int count);

  /// No description provided for @refreshToastEmpty.
  ///
  /// In en, this message translates to:
  /// **'No feeds to refresh — add a source first'**
  String get refreshToastEmpty;

  /// No description provided for @brightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get brightness;

  /// No description provided for @brightnessSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get brightnessSystem;

  /// No description provided for @brightnessLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get brightnessLight;

  /// No description provided for @brightnessDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get brightnessDark;

  /// No description provided for @manageFeeds.
  ///
  /// In en, this message translates to:
  /// **'Manage Feeds'**
  String get manageFeeds;

  /// No description provided for @noFeedsSubscribed.
  ///
  /// In en, this message translates to:
  /// **'No feeds subscribed.\nAdd one from the Home Screen.'**
  String get noFeedsSubscribed;

  /// No description provided for @removeFeed.
  ///
  /// In en, this message translates to:
  /// **'Remove Feed'**
  String get removeFeed;

  /// No description provided for @removeFeedConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to stop following \"{name}\"?'**
  String removeFeedConfirm(String name);

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @addFolder.
  ///
  /// In en, this message translates to:
  /// **'Add Category'**
  String get addFolder;

  /// No description provided for @newFolderName.
  ///
  /// In en, this message translates to:
  /// **'New Category Name'**
  String get newFolderName;

  /// No description provided for @folderAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'A category with this name already exists.'**
  String get folderAlreadyExists;

  /// No description provided for @pleaseEnterFolderName.
  ///
  /// In en, this message translates to:
  /// **'Please enter a category name'**
  String get pleaseEnterFolderName;

  /// No description provided for @moveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Move to Category'**
  String get moveToFolder;

  /// No description provided for @moveFeed.
  ///
  /// In en, this message translates to:
  /// **'Move Feed'**
  String get moveFeed;

  /// No description provided for @feedMovedToFolder.
  ///
  /// In en, this message translates to:
  /// **'\"{feedName}\" moved to \"{folderName}\" category'**
  String feedMovedToFolder(String feedName, String folderName);

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @enableNotifications.
  ///
  /// In en, this message translates to:
  /// **'Enable Notifications'**
  String get enableNotifications;

  /// No description provided for @enableNotificationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Get notified about new articles'**
  String get enableNotificationsDesc;

  /// No description provided for @digestMode.
  ///
  /// In en, this message translates to:
  /// **'Notification Mode'**
  String get digestMode;

  /// No description provided for @digestInstant.
  ///
  /// In en, this message translates to:
  /// **'Instant'**
  String get digestInstant;

  /// No description provided for @digestDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily Summary'**
  String get digestDaily;

  /// No description provided for @digestWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly Summary'**
  String get digestWeekly;

  /// No description provided for @quietHours.
  ///
  /// In en, this message translates to:
  /// **'Quiet Hours'**
  String get quietHours;

  /// No description provided for @quietHoursDesc.
  ///
  /// In en, this message translates to:
  /// **'Mute notifications during these hours'**
  String get quietHoursDesc;

  /// No description provided for @quietHoursEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable Quiet Hours'**
  String get quietHoursEnabled;

  /// No description provided for @quietHoursFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get quietHoursFrom;

  /// No description provided for @quietHoursTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get quietHoursTo;

  /// No description provided for @newArticlesNotification.
  ///
  /// In en, this message translates to:
  /// **'{count} new articles'**
  String newArticlesNotification(int count);

  /// No description provided for @feedNotifications.
  ///
  /// In en, this message translates to:
  /// **'Feed Notifications'**
  String get feedNotifications;

  /// No description provided for @notificationsNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Notifications are not supported on this platform'**
  String get notificationsNotSupported;

  /// No description provided for @notificationsSupportedPlatforms.
  ///
  /// In en, this message translates to:
  /// **'Supported platforms: Android, iOS'**
  String get notificationsSupportedPlatforms;

  /// No description provided for @fullTextExtraction.
  ///
  /// In en, this message translates to:
  /// **'Full-Text Mode'**
  String get fullTextExtraction;

  /// No description provided for @fullTextExtractionDesc.
  ///
  /// In en, this message translates to:
  /// **'Fetch full content from the original webpage'**
  String get fullTextExtractionDesc;

  /// No description provided for @fullTextLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading full article…'**
  String get fullTextLoading;

  /// No description provided for @fullTextFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load full content. Showing feed excerpt.'**
  String get fullTextFailed;

  /// Shown under the reading-mode switch when the page has nothing beyond the feed body, because the feed already carries the whole article.
  ///
  /// In en, this message translates to:
  /// **'This feed already includes the full article.'**
  String get feedHasFullArticle;

  /// No description provided for @fullTextToggle.
  ///
  /// In en, this message translates to:
  /// **'Full-Text'**
  String get fullTextToggle;

  /// No description provided for @readingModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get readingModeLabel;

  /// No description provided for @modeShort.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get modeShort;

  /// No description provided for @modeFull.
  ///
  /// In en, this message translates to:
  /// **'Full Article'**
  String get modeFull;

  /// No description provided for @fullTextDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get fullTextDefault;

  /// No description provided for @fullTextOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get fullTextOn;

  /// No description provided for @fullTextOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get fullTextOff;

  /// No description provided for @refreshInterval.
  ///
  /// In en, this message translates to:
  /// **'Refresh interval'**
  String get refreshInterval;

  /// No description provided for @refreshIntervalDefault.
  ///
  /// In en, this message translates to:
  /// **'App default'**
  String get refreshIntervalDefault;

  /// No description provided for @refreshEveryHour.
  ///
  /// In en, this message translates to:
  /// **'Every hour'**
  String get refreshEveryHour;

  /// No description provided for @refreshEvery6Hours.
  ///
  /// In en, this message translates to:
  /// **'Every 6 hours'**
  String get refreshEvery6Hours;

  /// No description provided for @refreshDaily.
  ///
  /// In en, this message translates to:
  /// **'Once a day'**
  String get refreshDaily;

  /// No description provided for @searchHistory.
  ///
  /// In en, this message translates to:
  /// **'Search History'**
  String get searchHistory;

  /// No description provided for @clearSearchHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear Search History'**
  String get clearSearchHistory;

  /// No description provided for @clearSearchHistoryDesc.
  ///
  /// In en, this message translates to:
  /// **'Remove all saved search queries'**
  String get clearSearchHistoryDesc;

  /// No description provided for @searchHistoryCleared.
  ///
  /// In en, this message translates to:
  /// **'Search history cleared.'**
  String get searchHistoryCleared;

  /// No description provided for @recentSearches.
  ///
  /// In en, this message translates to:
  /// **'Recent Searches'**
  String get recentSearches;

  /// No description provided for @factoryReset.
  ///
  /// In en, this message translates to:
  /// **'Factory Reset'**
  String get factoryReset;

  /// No description provided for @factoryResetDesc.
  ///
  /// In en, this message translates to:
  /// **'Erase all data and restore default settings'**
  String get factoryResetDesc;

  /// No description provided for @factoryResetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Are you sure?'**
  String get factoryResetConfirmTitle;

  /// No description provided for @factoryResetConfirmDesc.
  ///
  /// In en, this message translates to:
  /// **'Permanently erases feeds and folders, bookmarks with their saved text and images, settings, history, pending downloads, widget and notification content, and in-app browser sessions — site logins may be signed out. Operating-system permissions, widget placement, the external browser, and exported files are not affected. This cannot be undone.'**
  String get factoryResetConfirmDesc;

  /// No description provided for @factoryResetSuccess.
  ///
  /// In en, this message translates to:
  /// **'All data and settings have been erased.'**
  String get factoryResetSuccess;

  /// No description provided for @factoryResetPartialError.
  ///
  /// In en, this message translates to:
  /// **'Reset completed, but some offline data could not be erased. It will be cleaned up automatically later.'**
  String get factoryResetPartialError;

  /// No description provided for @factoryResetNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start the reset. Nothing was deleted; try again.'**
  String get factoryResetNotStarted;

  /// No description provided for @lifecycleProtectionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Storage protection couldn\'t start. Refreshing and offline saving are paused until it recovers; your data is unchanged.'**
  String get lifecycleProtectionUnavailable;

  /// No description provided for @articleStatusReadyInCache.
  ///
  /// In en, this message translates to:
  /// **'Ready in cache'**
  String get articleStatusReadyInCache;

  /// No description provided for @articleStatusSavedCopyReady.
  ///
  /// In en, this message translates to:
  /// **'Saved copy ready'**
  String get articleStatusSavedCopyReady;

  /// No description provided for @articleStatusTextSaved.
  ///
  /// In en, this message translates to:
  /// **'Text saved'**
  String get articleStatusTextSaved;

  /// No description provided for @articleStatusTextCached.
  ///
  /// In en, this message translates to:
  /// **'Text cached'**
  String get articleStatusTextCached;

  /// No description provided for @articleStatusSaveRequested.
  ///
  /// In en, this message translates to:
  /// **'Save requested'**
  String get articleStatusSaveRequested;

  /// No description provided for @articleStatusCouldNotSave.
  ///
  /// In en, this message translates to:
  /// **'Could not save'**
  String get articleStatusCouldNotSave;

  /// No description provided for @articleStatusRssSaved.
  ///
  /// In en, this message translates to:
  /// **'RSS text saved'**
  String get articleStatusRssSaved;

  /// Bookmark status when the saved copy is only the feed's short excerpt, not the full article
  ///
  /// In en, this message translates to:
  /// **'Only the feed summary is saved'**
  String get articleStatusSummaryOnlySaved;

  /// No description provided for @articleStatusRssCached.
  ///
  /// In en, this message translates to:
  /// **'RSS text cached'**
  String get articleStatusRssCached;

  /// No description provided for @articleStatusReadableSession.
  ///
  /// In en, this message translates to:
  /// **'Readable in this session'**
  String get articleStatusReadableSession;

  /// No description provided for @articleWaitUnmetered.
  ///
  /// In en, this message translates to:
  /// **'Waiting for unmetered network'**
  String get articleWaitUnmetered;

  /// No description provided for @articleWaitRetryEarliest.
  ///
  /// In en, this message translates to:
  /// **'Retry allowed earliest at {time}'**
  String articleWaitRetryEarliest(String time);

  /// No description provided for @articleWaitServer.
  ///
  /// In en, this message translates to:
  /// **'Waiting on the source'**
  String get articleWaitServer;

  /// No description provided for @articleWaitUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Some content unavailable'**
  String get articleWaitUnavailable;

  /// No description provided for @articleImagesCount.
  ///
  /// In en, this message translates to:
  /// **'Images {done}/{total}'**
  String articleImagesCount(int done, int total);

  /// No description provided for @articleRetryMissing.
  ///
  /// In en, this message translates to:
  /// **'Retry missing parts'**
  String get articleRetryMissing;

  /// No description provided for @articleRetrySave.
  ///
  /// In en, this message translates to:
  /// **'Retry save'**
  String get articleRetrySave;

  /// No description provided for @articleSavedCopyNotice.
  ///
  /// In en, this message translates to:
  /// **'Saved copy — the current version could not be fetched'**
  String get articleSavedCopyNotice;

  /// No description provided for @articleSavedDateUnknown.
  ///
  /// In en, this message translates to:
  /// **'Save date unknown'**
  String get articleSavedDateUnknown;

  /// No description provided for @articleSessionOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Current text is only readable in this session; the persistent save failed'**
  String get articleSessionOnlyNote;

  /// No description provided for @articleArchiveMigrating.
  ///
  /// In en, this message translates to:
  /// **'Offline library is being upgraded. Saved articles will appear when it finishes.'**
  String get articleArchiveMigrating;

  /// No description provided for @articleArchiveUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The offline library cannot be opened right now. Saved articles were not deleted.'**
  String get articleArchiveUnavailable;

  /// No description provided for @browserMode.
  ///
  /// In en, this message translates to:
  /// **'Browser Mode'**
  String get browserMode;

  /// No description provided for @browserBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Built-in Browser'**
  String get browserBuiltin;

  /// No description provided for @browserExternal.
  ///
  /// In en, this message translates to:
  /// **'External Browser'**
  String get browserExternal;

  /// No description provided for @browserSystem.
  ///
  /// In en, this message translates to:
  /// **'System In-App Browser'**
  String get browserSystem;

  /// No description provided for @browserSystemMobileOnly.
  ///
  /// In en, this message translates to:
  /// **'System In-App Browser is only available on mobile devices (Android & iOS)'**
  String get browserSystemMobileOnly;

  /// No description provided for @adBlocker.
  ///
  /// In en, this message translates to:
  /// **'Ad Blocker'**
  String get adBlocker;

  /// No description provided for @adBlockerDesc.
  ///
  /// In en, this message translates to:
  /// **'Block ads and trackers in the in-app browser'**
  String get adBlockerDesc;

  /// No description provided for @webviewDarkMode.
  ///
  /// In en, this message translates to:
  /// **'In-App Browser Dark Mode'**
  String get webviewDarkMode;

  /// No description provided for @webviewDarkModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Apply dark mode to articles viewed inside the app'**
  String get webviewDarkModeDesc;

  /// No description provided for @semanticToggleRead.
  ///
  /// In en, this message translates to:
  /// **'Toggle read status'**
  String get semanticToggleRead;

  /// No description provided for @semanticToggleBookmark.
  ///
  /// In en, this message translates to:
  /// **'Toggle bookmark'**
  String get semanticToggleBookmark;

  /// No description provided for @semanticMarkAsRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get semanticMarkAsRead;

  /// No description provided for @semanticMarkAsUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get semanticMarkAsUnread;

  /// No description provided for @semanticBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark article'**
  String get semanticBookmark;

  /// No description provided for @semanticRemoveBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get semanticRemoveBookmark;

  /// No description provided for @removeBookmarkTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark?'**
  String get removeBookmarkTitle;

  /// No description provided for @removeBookmarkConfirm.
  ///
  /// In en, this message translates to:
  /// **'Permanent protection will be removed. The last copy may no longer be available from the source; a normal temporary or shared copy may remain.'**
  String get removeBookmarkConfirm;

  /// No description provided for @bookmarkRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove the bookmark. Please try again.'**
  String get bookmarkRemoveFailed;

  /// No description provided for @semanticArticleRead.
  ///
  /// In en, this message translates to:
  /// **'Read article'**
  String get semanticArticleRead;

  /// No description provided for @semanticArticleUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread article'**
  String get semanticArticleUnread;

  /// No description provided for @semanticOpenArticle.
  ///
  /// In en, this message translates to:
  /// **'Open article: {title}'**
  String semanticOpenArticle(String title);

  /// No description provided for @semanticSettingInfo.
  ///
  /// In en, this message translates to:
  /// **'About {setting}'**
  String semanticSettingInfo(String setting);

  /// No description provided for @semanticFilterUnread.
  ///
  /// In en, this message translates to:
  /// **'Filter unread articles'**
  String get semanticFilterUnread;

  /// No description provided for @semanticShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all articles'**
  String get semanticShowAll;

  /// No description provided for @semanticOpenSearch.
  ///
  /// In en, this message translates to:
  /// **'Open search'**
  String get semanticOpenSearch;

  /// No description provided for @semanticCloseSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get semanticCloseSearch;

  /// No description provided for @semanticAddFeed.
  ///
  /// In en, this message translates to:
  /// **'Add new feed'**
  String get semanticAddFeed;

  /// Label of the floating button that opens Add feed on the feed and folder tabs.
  ///
  /// In en, this message translates to:
  /// **'Add feed'**
  String get addFeedButton;

  /// No description provided for @semanticOfflineCached.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get semanticOfflineCached;

  /// No description provided for @debugScreen.
  ///
  /// In en, this message translates to:
  /// **'Debug Console'**
  String get debugScreen;

  /// No description provided for @debugScreenDesc.
  ///
  /// In en, this message translates to:
  /// **'Internal diagnostics and storage metrics'**
  String get debugScreenDesc;

  /// No description provided for @syncStatus.
  ///
  /// In en, this message translates to:
  /// **'Sync Status'**
  String get syncStatus;

  /// No description provided for @syncActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get syncActive;

  /// No description provided for @syncInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get syncInactive;

  /// No description provided for @syncInProgress.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncInProgress;

  /// No description provided for @lastSyncTime.
  ///
  /// In en, this message translates to:
  /// **'Last Sync'**
  String get lastSyncTime;

  /// No description provided for @lastSyncDuration.
  ///
  /// In en, this message translates to:
  /// **'Sync Duration'**
  String get lastSyncDuration;

  /// No description provided for @noSyncYet.
  ///
  /// In en, this message translates to:
  /// **'No sync yet'**
  String get noSyncYet;

  /// No description provided for @hiveStorage.
  ///
  /// In en, this message translates to:
  /// **'Hive Storage'**
  String get hiveStorage;

  /// No description provided for @settingsBoxSize.
  ///
  /// In en, this message translates to:
  /// **'Settings Box'**
  String get settingsBoxSize;

  /// No description provided for @feedsBoxSize.
  ///
  /// In en, this message translates to:
  /// **'Feeds Box'**
  String get feedsBoxSize;

  /// No description provided for @bookmarksBoxSize.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks Box'**
  String get bookmarksBoxSize;

  /// No description provided for @dataSummary.
  ///
  /// In en, this message translates to:
  /// **'Data Summary'**
  String get dataSummary;

  /// No description provided for @totalArticlesCached.
  ///
  /// In en, this message translates to:
  /// **'Cached Articles'**
  String get totalArticlesCached;

  /// No description provided for @readArticles.
  ///
  /// In en, this message translates to:
  /// **'Read Articles'**
  String get readArticles;

  /// No description provided for @bookmarkedArticles.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked Articles'**
  String get bookmarkedArticles;

  /// No description provided for @subscribedFeeds.
  ///
  /// In en, this message translates to:
  /// **'Subscribed Feeds'**
  String get subscribedFeeds;

  /// No description provided for @backgroundSync.
  ///
  /// In en, this message translates to:
  /// **'Background Sync'**
  String get backgroundSync;

  /// No description provided for @estimatedReadTime.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min read'**
  String estimatedReadTime(int minutes);

  /// No description provided for @lessThanOneMinRead.
  ///
  /// In en, this message translates to:
  /// **'Less than 1 min read'**
  String get lessThanOneMinRead;

  /// No description provided for @articlePosition.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String articlePosition(int current, int total);

  /// No description provided for @semanticNextArticle.
  ///
  /// In en, this message translates to:
  /// **'Next article'**
  String get semanticNextArticle;

  /// No description provided for @semanticPreviousArticle.
  ///
  /// In en, this message translates to:
  /// **'Previous article'**
  String get semanticPreviousArticle;

  /// No description provided for @semanticReadingProgress.
  ///
  /// In en, this message translates to:
  /// **'Reading progress'**
  String get semanticReadingProgress;

  /// No description provided for @whatIsRssTitle1.
  ///
  /// In en, this message translates to:
  /// **'Your Personal Newspaper'**
  String get whatIsRssTitle1;

  /// No description provided for @whatIsRssDesc1.
  ///
  /// In en, this message translates to:
  /// **'Think of RSS like a personalized newspaper delivery system. Instead of visiting 10 different websites every day to check for new articles, you just give this app the website\'s \"RSS address\".\n\nWhenever the website publishes something new, it automatically arrives here in your feed. No algorithms deciding what you see, no distractions, and no overflowing email inboxes.'**
  String get whatIsRssDesc1;

  /// No description provided for @whatIsRssTitle2.
  ///
  /// In en, this message translates to:
  /// **'How to find new RSS feeds?'**
  String get whatIsRssTitle2;

  /// No description provided for @whatIsRssDesc2.
  ///
  /// In en, this message translates to:
  /// **'Finding feeds is easier than you might think. Here are the most common ways to find them:'**
  String get whatIsRssDesc2;

  /// No description provided for @whatIsRssMethod1Title.
  ///
  /// In en, this message translates to:
  /// **'Look for the Icon'**
  String get whatIsRssMethod1Title;

  /// No description provided for @whatIsRssMethod1Desc.
  ///
  /// In en, this message translates to:
  /// **'Many blogs and news sites have a specific RSS icon on their homepage or in their footer.'**
  String get whatIsRssMethod1Desc;

  /// No description provided for @whatIsRssMethod2Title.
  ///
  /// In en, this message translates to:
  /// **'Paste the Feed Address'**
  String get whatIsRssMethod2Title;

  /// No description provided for @whatIsRssMethod2Desc.
  ///
  /// In en, this message translates to:
  /// **'When you tap \'Add Feed\', paste the site\'s RSS address. Most sites use their web address plus /feed or /rss (like techcrunch.com/feed). Not sure where to start? Browse Suggested Feeds instead.'**
  String get whatIsRssMethod2Desc;

  /// No description provided for @whatIsRssMethod3Title.
  ///
  /// In en, this message translates to:
  /// **'Use Suggested Feeds'**
  String get whatIsRssMethod3Title;

  /// No description provided for @whatIsRssMethod3Desc.
  ///
  /// In en, this message translates to:
  /// **'Not sure where to start? Check out our \'Suggested Feeds\' section in the menu to browse curated lists of great content separated by category.'**
  String get whatIsRssMethod3Desc;

  /// No description provided for @gotItLetsRead.
  ///
  /// In en, this message translates to:
  /// **'Got it, let\'s read!'**
  String get gotItLetsRead;

  /// No description provided for @contactUs.
  ///
  /// In en, this message translates to:
  /// **'Contact Us'**
  String get contactUs;

  /// No description provided for @contactUsDesc.
  ///
  /// In en, this message translates to:
  /// **'Send us feedback or report an issue'**
  String get contactUsDesc;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @privacyPolicyDesc.
  ///
  /// In en, this message translates to:
  /// **'How we handle your data'**
  String get privacyPolicyDesc;

  /// No description provided for @termsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get termsOfService;

  /// No description provided for @termsOfServiceDesc.
  ///
  /// In en, this message translates to:
  /// **'Usage terms and conditions'**
  String get termsOfServiceDesc;

  /// No description provided for @openSourceLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get openSourceLicenses;

  /// No description provided for @openSourceLicensesDesc.
  ///
  /// In en, this message translates to:
  /// **'Third-party libraries used in this app'**
  String get openSourceLicensesDesc;

  /// No description provided for @developerInfo.
  ///
  /// In en, this message translates to:
  /// **'Developed by DevOpen'**
  String get developerInfo;

  /// No description provided for @developerInfoDesc.
  ///
  /// In en, this message translates to:
  /// **'Talha Aksoy & Eren Gün'**
  String get developerInfoDesc;

  /// No description provided for @tabGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get tabGlobal;

  /// No description provided for @tabTurkish.
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get tabTurkish;

  /// No description provided for @categoriesSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get categoriesSheetTitle;

  /// No description provided for @onboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick Your Interests'**
  String get onboardingTitle;

  /// No description provided for @onboardingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose the categories you want to follow. We\'ll add the top feeds to get you started.'**
  String get onboardingSubtitle;

  /// No description provided for @onboardingContinue.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get onboardingContinue;

  /// No description provided for @onboardingExploreHint.
  ///
  /// In en, this message translates to:
  /// **'You can discover more sources anytime in Suggested Feeds.'**
  String get onboardingExploreHint;

  /// No description provided for @onboardingLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load categories. Check your connection and try again.'**
  String get onboardingLoadError;

  /// No description provided for @onboardingSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get onboardingSkip;

  /// No description provided for @addCategoryEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Add a category to organize your feeds.'**
  String get addCategoryEmptyHint;

  /// No description provided for @siteNameHint.
  ///
  /// In en, this message translates to:
  /// **'TechCrunch, BBC News…'**
  String get siteNameHint;

  /// No description provided for @folderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Tech, Sports, Finance…'**
  String get folderNameHint;

  /// No description provided for @aboutApp.
  ///
  /// In en, this message translates to:
  /// **'About App'**
  String get aboutApp;

  /// No description provided for @lastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated: June 2026'**
  String get lastUpdated;

  /// No description provided for @translateArticle.
  ///
  /// In en, this message translates to:
  /// **'Translate Article'**
  String get translateArticle;

  /// No description provided for @translationSourceLang.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get translationSourceLang;

  /// No description provided for @translationTargetLang.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get translationTargetLang;

  /// No description provided for @translationTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get translationTranslate;

  /// No description provided for @translationClear.
  ///
  /// In en, this message translates to:
  /// **'Show Original'**
  String get translationClear;

  /// No description provided for @translationInProgress.
  ///
  /// In en, this message translates to:
  /// **'Translating…'**
  String get translationInProgress;

  /// No description provided for @translationError.
  ///
  /// In en, this message translates to:
  /// **'Translation failed. Please try again.'**
  String get translationError;

  /// No description provided for @translationSwapLanguages.
  ///
  /// In en, this message translates to:
  /// **'Swap languages'**
  String get translationSwapLanguages;

  /// No description provided for @translationNeedsDownload.
  ///
  /// In en, this message translates to:
  /// **'Language packs required to translate.'**
  String get translationNeedsDownload;

  /// No description provided for @translationGoToDownload.
  ///
  /// In en, this message translates to:
  /// **'Download Language Packs'**
  String get translationGoToDownload;

  /// No description provided for @languagePacks.
  ///
  /// In en, this message translates to:
  /// **'Language Packs'**
  String get languagePacks;

  /// No description provided for @languagePacksDesc.
  ///
  /// In en, this message translates to:
  /// **'Manage on-device translation models'**
  String get languagePacksDesc;

  /// No description provided for @languagePackDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get languagePackDownload;

  /// No description provided for @languagePackDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get languagePackDelete;

  /// No description provided for @languagePackRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get languagePackRequired;

  /// No description provided for @languagePackDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get languagePackDownloading;

  /// No description provided for @languagePackCheckingStatus.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get languagePackCheckingStatus;

  /// No description provided for @bookmarksSwipeHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe left on any article to save it here.'**
  String get bookmarksSwipeHint;

  /// No description provided for @readSwipeHint.
  ///
  /// In en, this message translates to:
  /// **'Tip: swipe an article right to mark it as read or unread.'**
  String get readSwipeHint;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get retry;

  /// No description provided for @feedAddError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find a feed at this address. Check the URL, or try the site\'s home page.'**
  String get feedAddError;

  /// No description provided for @backupExported.
  ///
  /// In en, this message translates to:
  /// **'Backup exported.'**
  String get backupExported;

  /// No description provided for @addFeedOffline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Try again when you\'re connected.'**
  String get addFeedOffline;

  /// No description provided for @chooseFeed.
  ///
  /// In en, this message translates to:
  /// **'Choose a feed'**
  String get chooseFeed;

  /// No description provided for @noLinkInShare.
  ///
  /// In en, this message translates to:
  /// **'The shared text has no link to follow.'**
  String get noLinkInShare;

  /// No description provided for @keywordRulesHelp.
  ///
  /// In en, this message translates to:
  /// **'A word or phrase matches whole words. Write /…/ for a pattern; start with title: to check titles only.'**
  String get keywordRulesHelp;

  /// No description provided for @invalidKeywordRule.
  ///
  /// In en, this message translates to:
  /// **'This pattern is not valid.'**
  String get invalidKeywordRule;

  /// No description provided for @keywordRuleInvalidStored.
  ///
  /// In en, this message translates to:
  /// **'This rule can\'t be applied. Tap to edit it, or remove it.'**
  String get keywordRuleInvalidStored;

  /// No description provided for @keywordRuleTooSlow.
  ///
  /// In en, this message translates to:
  /// **'This pattern took too long and is paused. Tap to simplify it, or remove it.'**
  String get keywordRuleTooSlow;

  /// No description provided for @readKeywords.
  ///
  /// In en, this message translates to:
  /// **'Mark read automatically'**
  String get readKeywords;

  /// No description provided for @readKeywordsDesc.
  ///
  /// In en, this message translates to:
  /// **'Articles matching these are marked read as they arrive'**
  String get readKeywordsDesc;

  /// No description provided for @onlyKeywords.
  ///
  /// In en, this message translates to:
  /// **'Only show matching'**
  String get onlyKeywords;

  /// No description provided for @editTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get editTags;

  /// No description provided for @editTagsHint.
  ///
  /// In en, this message translates to:
  /// **'edit tags'**
  String get editTagsHint;

  /// No description provided for @addTagHint.
  ///
  /// In en, this message translates to:
  /// **'New tag'**
  String get addTagHint;

  /// No description provided for @tagsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get tagsAll;

  /// No description provided for @tagHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press a bookmark to tag it'**
  String get tagHint;

  /// No description provided for @saveSearch.
  ///
  /// In en, this message translates to:
  /// **'Save search'**
  String get saveSearch;

  /// No description provided for @savedSearches.
  ///
  /// In en, this message translates to:
  /// **'Saved searches'**
  String get savedSearches;

  /// No description provided for @savedSearchName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get savedSearchName;

  /// No description provided for @searchSaved.
  ///
  /// In en, this message translates to:
  /// **'Search saved'**
  String get searchSaved;

  /// No description provided for @saveToDevice.
  ///
  /// In en, this message translates to:
  /// **'Save to device'**
  String get saveToDevice;

  /// No description provided for @shareFile.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareFile;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @tagHintDesktop.
  ///
  /// In en, this message translates to:
  /// **'Right-click a bookmark to tag it'**
  String get tagHintDesktop;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Show all articles'**
  String get clearFilters;

  /// No description provided for @thirtyMinutes.
  ///
  /// In en, this message translates to:
  /// **'30 Minutes'**
  String get thirtyMinutes;

  /// No description provided for @semanticCategoryOptions.
  ///
  /// In en, this message translates to:
  /// **'Category options'**
  String get semanticCategoryOptions;

  /// No description provided for @filterSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filterSheetTitle;

  /// No description provided for @filterReadStatus.
  ///
  /// In en, this message translates to:
  /// **'Read status'**
  String get filterReadStatus;

  /// No description provided for @filterOptionUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get filterOptionUnread;

  /// No description provided for @filterOptionRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get filterOptionRead;

  /// No description provided for @filterApply.
  ///
  /// In en, this message translates to:
  /// **'Apply filters'**
  String get filterApply;

  /// No description provided for @filterClear.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get filterClear;

  /// No description provided for @linkCopiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard'**
  String get linkCopiedToClipboard;

  /// No description provided for @selectArticleToRead.
  ///
  /// In en, this message translates to:
  /// **'Select an article to read'**
  String get selectArticleToRead;

  /// No description provided for @previousArticle.
  ///
  /// In en, this message translates to:
  /// **'Previous article'**
  String get previousArticle;

  /// No description provided for @nextArticle.
  ///
  /// In en, this message translates to:
  /// **'Next article'**
  String get nextArticle;

  /// No description provided for @searchArticles.
  ///
  /// In en, this message translates to:
  /// **'Search articles'**
  String get searchArticles;

  /// No description provided for @articles.
  ///
  /// In en, this message translates to:
  /// **'Articles'**
  String get articles;

  /// No description provided for @refreshFeeds.
  ///
  /// In en, this message translates to:
  /// **'Refresh feeds'**
  String get refreshFeeds;

  /// No description provided for @legacyArchive.
  ///
  /// In en, this message translates to:
  /// **'Legacy archive'**
  String get legacyArchive;

  /// No description provided for @legacyArchiveDesc.
  ///
  /// In en, this message translates to:
  /// **'Copies saved before the per-source update whose source could not be proven'**
  String get legacyArchiveDesc;

  /// No description provided for @legacyArchiveEmpty.
  ///
  /// In en, this message translates to:
  /// **'No legacy copies.'**
  String get legacyArchiveEmpty;

  /// No description provided for @legacyArchiveUnverified.
  ///
  /// In en, this message translates to:
  /// **'Source unverified — shown as it was saved, never matched to a feed article.'**
  String get legacyArchiveUnverified;

  /// No description provided for @timeNow.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get timeNow;

  /// No description provided for @timeMinutesShort.
  ///
  /// In en, this message translates to:
  /// **'{count}m'**
  String timeMinutesShort(int count);

  /// No description provided for @timeHoursShort.
  ///
  /// In en, this message translates to:
  /// **'{count}h'**
  String timeHoursShort(int count);

  /// No description provided for @timeDaysShort.
  ///
  /// In en, this message translates to:
  /// **'{count}d'**
  String timeDaysShort(int count);

  /// No description provided for @swipeMarkedRead.
  ///
  /// In en, this message translates to:
  /// **'Marked as read'**
  String get swipeMarkedRead;

  /// No description provided for @swipeMarkedUnread.
  ///
  /// In en, this message translates to:
  /// **'Marked as unread'**
  String get swipeMarkedUnread;

  /// No description provided for @feedOptions.
  ///
  /// In en, this message translates to:
  /// **'Feed options'**
  String get feedOptions;

  /// No description provided for @appIcon.
  ///
  /// In en, this message translates to:
  /// **'App icon'**
  String get appIcon;

  /// No description provided for @appIconDefault.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get appIconDefault;

  /// No description provided for @appIconDisco.
  ///
  /// In en, this message translates to:
  /// **'Disco'**
  String get appIconDisco;

  /// No description provided for @appIconMelting.
  ///
  /// In en, this message translates to:
  /// **'Melting'**
  String get appIconMelting;

  /// No description provided for @appIconMidnight.
  ///
  /// In en, this message translates to:
  /// **'Midnight'**
  String get appIconMidnight;

  /// No description provided for @appIconWinter.
  ///
  /// In en, this message translates to:
  /// **'Winter'**
  String get appIconWinter;

  /// No description provided for @appIconSummer.
  ///
  /// In en, this message translates to:
  /// **'Summer'**
  String get appIconSummer;

  /// No description provided for @appIconBreakingNews.
  ///
  /// In en, this message translates to:
  /// **'Breaking news'**
  String get appIconBreakingNews;

  /// No description provided for @appIconPastel.
  ///
  /// In en, this message translates to:
  /// **'Pastel'**
  String get appIconPastel;

  /// No description provided for @appIconRetro.
  ///
  /// In en, this message translates to:
  /// **'Retro 8-bit'**
  String get appIconRetro;

  /// No description provided for @appIconChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change the app icon'**
  String get appIconChangeFailed;

  /// No description provided for @appIconNoteAndroid.
  ///
  /// In en, this message translates to:
  /// **'The icon changes after you leave the app; your home screen may take a moment to show it.'**
  String get appIconNoteAndroid;

  /// No description provided for @appIconNoteMacos.
  ///
  /// In en, this message translates to:
  /// **'Changes the Dock icon while the app is open. Finder keeps the classic icon.'**
  String get appIconNoteMacos;

  /// No description provided for @restoreRecoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'A backup restore was interrupted'**
  String get restoreRecoveryTitle;

  /// No description provided for @restoreRecoveryFailed.
  ///
  /// In en, this message translates to:
  /// **'The app could not finish undoing an interrupted backup restore. Your data stays as it is and nothing is changed until this is resolved. If the device is low on storage, free some space, then try again.'**
  String get restoreRecoveryFailed;

  /// No description provided for @restoreRecoveryCorrupted.
  ///
  /// In en, this message translates to:
  /// **'The record needed to undo an interrupted backup restore is damaged. Your data may be partly restored. You can keep the data as it is now; the damaged record is set aside, not deleted.'**
  String get restoreRecoveryCorrupted;

  /// No description provided for @restoreRecoveryUnsupported.
  ///
  /// In en, this message translates to:
  /// **'An interrupted backup restore was recorded by a different version of the app, so this version cannot undo it. Update the app and try again, or keep the data as it is now; the record is set aside, not deleted.'**
  String get restoreRecoveryUnsupported;

  /// No description provided for @restoreRecoveryStorage.
  ///
  /// In en, this message translates to:
  /// **'The app\'s storage cannot be read right now. Nothing has been changed. Try again.'**
  String get restoreRecoveryStorage;

  /// No description provided for @restoreRecoveryRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get restoreRecoveryRetry;

  /// No description provided for @restoreRecoveryKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep current data'**
  String get restoreRecoveryKeep;

  /// No description provided for @restoreRecoveryKeepConfirm.
  ///
  /// In en, this message translates to:
  /// **'Keep your data as it is now? The interrupted restore will not be undone.'**
  String get restoreRecoveryKeepConfirm;

  /// No description provided for @restoreInProgress.
  ///
  /// In en, this message translates to:
  /// **'Restoring backup…'**
  String get restoreInProgress;

  /// Home screen widget: header of the latest-news widget
  ///
  /// In en, this message translates to:
  /// **'Latest news'**
  String get widgetLatestTitle;

  /// Home screen widget: header of the category widget before a category is known
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get widgetCategoryTitle;

  /// Home screen widget: latest-news widget without articles
  ///
  /// In en, this message translates to:
  /// **'No news yet'**
  String get widgetLatestEmpty;

  /// Home screen widget: category widget without articles
  ///
  /// In en, this message translates to:
  /// **'No news in this category'**
  String get widgetCategoryEmpty;

  /// Category widget setup dialog: title
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get widgetConfigTitle;

  /// Category widget setup dialog: question
  ///
  /// In en, this message translates to:
  /// **'Which category should this widget show?'**
  String get widgetConfigPrompt;

  /// Category widget setup dialog: no categories yet
  ///
  /// In en, this message translates to:
  /// **'No categories yet. Open the app and load your feeds first.'**
  String get widgetConfigNoCategories;

  /// Category widget setup dialog: confirm button
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get widgetConfigOk;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'es', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
