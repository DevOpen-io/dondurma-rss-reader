import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../models/feed_item.dart';
import '../models/refresh_progress.dart';
import '../providers/feed_provider.dart';
import '../providers/settings_provider.dart';
import '../services/feed_date_groups.dart';
import '../widgets/app_drawer.dart';
import '../widgets/anchored_feed_list.dart';
import '../widgets/feed_list_item.dart';
import '../widgets/add_feed_dialog.dart';
import '../widgets/home/home_search_history_panel.dart';
import '../widgets/home/home_pagination_footer.dart';
import '../widgets/home/feed_empty_state.dart';
import '../widgets/home/feed_list_skeleton.dart';
import '../models/saved_search.dart';
import '../services/shared_links.dart';
import '../widgets/saved_searches.dart';
import '../widgets/home/add_category_dialog.dart';
import '../widgets/home/add_destination.dart';
import '../widgets/home/filter_bottom_sheet.dart';
import '../widgets/home/mark_all_read_button.dart';
import '../widgets/home/offline_banner.dart';
import '../widgets/home/pull_to_refresh.dart';
import '../widgets/home/refresh_progress_count.dart';
import '../widgets/constrained_width.dart';
import '../widgets/adaptive_dialog.dart';
import '../utils/app_toast.dart';
import '../utils/motion.dart';
import 'categories_screen.dart';
import 'bookmarks_screen.dart';
import 'settings_screen.dart';

/// Main screen with bottom navigation bar hosting Feeds, Folders, Bookmarks,
/// and Settings tabs. The Feeds tab includes a search bar, unread filter,
/// and category/feed selection via the drawer.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _isSearching = false;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // Android's predictive back reaches the app only while it claims back;
  // an open drawer must, or the system closes the app.
  bool _drawerOpen = false;
  final TextEditingController _searchController = TextEditingController();
  final _feedScroll = AnchoredScrollController();

  @override
  void initState() {
    super.initState();
    SharedLinks.pending.addListener(_openSharedLink);
    // A link shared before the home screen existed (cold start, onboarding).
    WidgetsBinding.instance.addPostFrameCallback((_) => _openSharedLink());
  }

  @override
  void dispose() {
    SharedLinks.pending.removeListener(_openSharedLink);
    _searchController.dispose();
    _feedScroll.dispose();
    super.dispose();
  }

  /// Runs a saved search on the feed tab: its scope, filters and query.
  void _openSearch(SavedSearch search) {
    setState(() {
      _selectedIndex = 0;
      _isSearching = true;
      _searchController.text = search.query;
    });
    context.read<FeedProvider>().applySavedSearch(search);
    // Show the results, not the keyboard the search field asks for.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => FocusManager.instance.primaryFocus?.unfocus(),
    );
  }

  /// Leaves search: the query goes to the history and the list shows all
  /// articles again. The close button and back (D-5) both end here.
  void _closeSearch() {
    context.read<SettingsProvider>().addSearchQuery(_searchController.text);
    setState(() {
      _isSearching = false;
      _searchController.clear();
    });
    context.read<FeedProvider>().setSearchQuery('');
  }

  /// A link shared from another app opens "Add feed" with it filled in.
  void _openSharedLink() {
    final text = SharedLinks.pending.value;
    if (text == null || !mounted) return;
    SharedLinks.pending.value = null;
    final url = sharedUrl(text);
    if (url == null) {
      showAppToast(
        AppLocalizations.of(context).noLinkInShare,
        type: AppToastType.info,
      );
      return;
    }
    if (_selectedIndex != 0) _onItemTapped(0);
    // One "Add feed" at a time: a new share replaces whatever is open.
    Navigator.of(context).popUntil((route) => route.isFirst);
    showAdaptiveSheet<void>(context, AddFeedDialog(initialUrl: url));
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  void _showAddFeedDialog() {
    showAdaptiveSheet<void>(context, const AddFeedDialog());
  }

  void _showAddFolderDialog() {
    showAdaptiveSheet<void>(context, const AddCategoryDialog());
  }

  Widget _buildHomeBody(
    BuildContext context,
    FeedProvider provider,
    List<FeedItem> todayItems,
    List<FeedItem> yesterdayItems,
    List<FeedItem> olderItems,
  ) {
    final l10n = AppLocalizations.of(context);
    final flat = context.select<SettingsProvider, bool>(
      (s) => s.articleListStyle == 'list',
    );
    final markOnScroll = context.select<SettingsProvider, bool>(
      (s) => s.markReadOnScroll,
    );
    final bool hasAnyItems =
        todayItems.isNotEmpty ||
        yesterdayItems.isNotEmpty ||
        olderItems.isNotEmpty;

    // Build a descriptor list — lightweight data objects, no widgets yet.
    // FeedListItem widgets are constructed lazily inside itemBuilder when the
    // row scrolls into view. This gives true virtualization equivalent to
    // React Virtuoso: only visible rows are in the widget tree.
    final List<_FeedListEntry> entries = [];

    if (todayItems.isNotEmpty) {
      entries.add(_HeaderEntry(l10n.today));
      for (final item in todayItems) {
        entries.add(_ItemEntry(item));
      }
    }
    if (yesterdayItems.isNotEmpty) {
      entries.add(_HeaderEntry(l10n.yesterday));
      for (final item in yesterdayItems) {
        entries.add(_ItemEntry(item));
      }
    }
    if (olderItems.isNotEmpty) {
      entries.add(_HeaderEntry(l10n.older));
      for (final item in olderItems) {
        entries.add(_ItemEntry(item));
      }
    }

    entries.add(const _WidgetEntry(HomePaginationFooter()));

    if (!hasAnyItems && !provider.isLoading) {
      entries.add(
        _WidgetEntry(
          FeedEmptyState(
            provider: provider,
            onAddFeed: _showAddFeedDialog,
            searchController: _searchController,
            showSwipeHint: true,
          ),
        ),
      );
    }

    entries.add(const _WidgetEntry(SizedBox(height: 16)));
    final articleIds = articleRowIds([
      ...todayItems,
      ...yesterdayItems,
      ...olderItems,
    ]);
    var articleIndex = 0;
    var auxiliaryIndex = 0;
    final rowIds = <Object>[
      for (final entry in entries)
        switch (entry) {
          _ItemEntry() => articleIds[articleIndex++],
          _HeaderEntry(:final label) => ('header', label),
          _WidgetEntry() => ('auxiliary', auxiliaryIndex++),
        },
    ];

    // The circle only answers the pull; once the refresh runs, the
    // floating pill (completed / total) is the screen's one progress.
    return PullToRefresh(
      onRefresh: () => provider.refreshAll(userInitiated: true),
      child: provider.isLoading && provider.items.isEmpty
          ? const FeedListSkeleton()
          : Column(
              children: [
                // ── Offline banner ─────────────────────────────────────────
                if (provider.isOffline && provider.items.isNotEmpty)
                  const OfflineBanner(),

                // ── Feed list — virtualized ────────────────────────────────
                // itemBuilder is called only for visible rows. FeedListItem
                // widgets for off-screen items are never constructed.
                Expanded(
                  child: FeedLoadMoreListener(
                    // One lazy viewport, anchored to the visible article when
                    // incoming source results insert/reorder rows above it.
                    child: AnchoredFeedList(
                      controller: _feedScroll,
                      scope: provider.listScope,
                      rowIds: rowIds,
                      isArticle: (index) => entries[index] is _ItemEntry,
                      onArticlesScrolledPast: markOnScroll
                          ? (indexes) => provider.markItemsAsRead([
                              for (final i in indexes)
                                if (entries[i] case _ItemEntry(:final item))
                                  item,
                            ])
                          : null,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return switch (entry) {
                          _HeaderEntry(:final label) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _buildSectionHeader(label),
                          ),
                          _ItemEntry(:final item) => Padding(
                            // List rows run edge to edge; cards keep margins.
                            padding: EdgeInsets.symmetric(
                              horizontal: flat ? 0 : 16,
                            ),
                            child: FeedListItem(item: item, flat: flat),
                          ),
                          _WidgetEntry(:final child) => child,
                        };
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final appBarTitle = context.select<FeedProvider, String>((p) {
      switch (_selectedIndex) {
        case 1:
          return l10n.foldersTab;
        case 2:
          return l10n.bookmarksTab;
        case 3:
          return l10n.settingsTab;
        case 0:
        default:
          // A single feed is titled with its own name, not its folder's.
          final feedUrl = p.selectedFeedUrl;
          if (feedUrl != null) {
            for (final sub in p.subscriptionProvider?.subscriptions ?? []) {
              if (sub.url == feedUrl) return sub.name;
            }
          }
          return p.selectedCategory ?? l10n.myFeeds;
      }
    });
    final hasActiveFilter = context.select<FeedProvider, bool>(
      (p) => p.hasActiveSheetFilter,
    );

    // The feed tab hands the Scaffold its top-aware controller so an iOS
    // status-bar tap reaches the real head, not the rebased center. It is
    // not inherited by other scrollables; other tabs keep the route's.
    final routeScroll = PrimaryScrollController.maybeOf(context);
    final feedTab = _selectedIndex == 0 || routeScroll == null;
    // A landscape phone has no height to spare for a bottom bar: the tabs
    // and the add action move to a rail beside the content. A portrait
    // window in split screen keeps the bar.
    final size = MediaQuery.sizeOf(context);
    final useRail = size.height < 480 && size.width > size.height;
    AddDestination addDestination({bool showLabel = true}) =>
        _selectedIndex == 1
        ? AddDestination(
            key: const ValueKey('add-folder'),
            label: l10n.addFolder,
            onPressed: _showAddFolderDialog,
            showLabel: showLabel,
          )
        : AddDestination(
            key: const ValueKey('add-feed'),
            label: l10n.addFeedButton,
            onPressed: _showAddFeedDialog,
            showLabel: showLabel,
          );
    final scaffold = Scaffold(
      key: _scaffoldKey,
      onDrawerChanged: (open) => setState(() => _drawerOpen = open),
      appBar: AppBar(
        title: AnimatedSwitcher(
          duration: motionDuration(context, const Duration(milliseconds: 300)),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return FadeTransition(opacity: animation, child: child);
          },
          child: _isSearching && _selectedIndex == 0
              ? TextField(
                  key: const ValueKey('searchField'),
                  controller: _searchController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: l10n.searchFeeds,
                    border: InputBorder.none,
                    hintStyle: TextStyle(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                  ),
                  onChanged: (value) {
                    context.read<FeedProvider>().setSearchQuery(value);
                  },
                  // addSearchQuery trims and ignores empty queries.
                  onSubmitted: (value) =>
                      context.read<SettingsProvider>().addSearchQuery(value),
                )
              : _FittedTitle(appBarTitle, key: ValueKey(appBarTitle)),
        ),
        actions: [
          if (_selectedIndex == 0) ...[
            if (!_isSearching) FilterSheetButton(active: hasActiveFilter),
            if (_isSearching)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.semanticCloseSearch,
                onPressed: _closeSearch,
              )
            else
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: l10n.semanticOpenSearch,
                onPressed: () {
                  setState(() {
                    _isSearching = true;
                  });
                },
              ),
            PopupMenuButton<_FeedMenuAction>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _FeedMenuAction.markRead,
                  enabled: context.read<FeedProvider>().hasUnreadInView,
                  child: Text(l10n.markAllAsRead),
                ),
                if (_isSearching)
                  PopupMenuItem(
                    value: _FeedMenuAction.saveSearch,
                    enabled: context
                        .read<FeedProvider>()
                        .searchQuery
                        .trim()
                        .isNotEmpty,
                    child: Text(l10n.saveSearch),
                  ),
              ],
              onSelected: (action) => switch (action) {
                _FeedMenuAction.markRead => showMarkReadDialog(context),
                _FeedMenuAction.saveSearch => saveCurrentSearch(context),
              },
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      drawer: AppDrawer(
        onFeedSelected: () {
          if (_selectedIndex != 0) {
            _onItemTapped(0);
          }
        },
        onSavedSearch: _openSearch,
      ),
      body: _besideRail(
        useRail ? addDestination(showLabel: false) : null,
        _selectedIndex == 0
            ? Selector<FeedProvider, _FeedTabInputs>(
                selector: (_, p) => (
                  groups: p.dateGroups,
                  isLoading: p.isLoading,
                  isOffline: p.isOffline,
                  hasItems: p.items.isNotEmpty,
                  filters: (
                    category: p.selectedCategory,
                    sheetFilter: p.hasActiveSheetFilter,
                    search: p.searchQuery,
                    unreadOnly: p.showUnreadOnly,
                  ),
                ),
                builder: (context, inputs, _) {
                  final provider = context.read<FeedProvider>();
                  final todayItems = inputs.groups.today;
                  final yesterdayItems = inputs.groups.yesterday;
                  final olderItems = inputs.groups.older;
                  return Column(
                    children: [
                      // ── Search history suggestions ────────────────────────────
                      if (_isSearching)
                        HomeSearchHistoryPanel(
                          searchController: _searchController,
                          onQuerySelected: (query) {
                            _searchController.text = query;
                            _searchController.selection =
                                TextSelection.fromPosition(
                                  TextPosition(offset: query.length),
                                );
                            provider.setSearchQuery(query);
                          },
                        ),
                      Expanded(
                        child: ConstrainedWidth(
                          child: Stack(
                            children: [
                              _buildHomeBody(
                                context,
                                provider,
                                todayItems,
                                yesterdayItems,
                                olderItems,
                              ),
                              // Compact pull-to-refresh progress — floats above
                              // the list so it never shifts layout or crowds
                              // the AppBar actions.
                              Positioned(
                                top: 8,
                                left: 0,
                                right: 0,
                                child: _RefreshProgressPill(
                                  progress: provider.refreshProgress,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              )
            : _selectedIndex == 1
            ? CategoriesScreen(onFeedSelected: () => _onItemTapped(0))
            : _selectedIndex == 2
            ? const BookmarksScreen()
            : const SettingsScreen(),
      ),
      // Standard bar: fixed to the bottom edge. Adding is the one action
      // every new reader looks for, so it sits in the middle of the bar on
      // every tab: a folder on the folder tab, a feed everywhere else.
      bottomNavigationBar: useRail
          ? null
          : ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: ConstrainedWidth(
                maxWidth: 480,
                child: NavigationBar(
                  height: 68,
                  labelTextStyle: _fittedTabLabels(context, [
                    l10n.feedsTab,
                    l10n.foldersTab,
                    l10n.bookmarksTab,
                    l10n.settingsTab,
                  ]),
                  // The add action is the bar's middle slot, not a tab.
                  selectedIndex: _selectedIndex < 2
                      ? _selectedIndex
                      : _selectedIndex + 1,
                  onDestinationSelected: (index) {
                    if (index != 2) {
                      _onItemTapped(index < 2 ? index : index - 1);
                    }
                  },
                  destinations: [
                    _tab(0, Icons.list_outlined, Icons.list, l10n.feedsTab),
                    _tab(
                      1,
                      Icons.folder_outlined,
                      Icons.folder,
                      l10n.foldersTab,
                    ),
                    addDestination(),
                    _tab(
                      2,
                      Icons.bookmark_border,
                      Icons.bookmark,
                      l10n.bookmarksTab,
                    ),
                    _tab(
                      3,
                      Icons.settings_outlined,
                      Icons.settings,
                      l10n.settingsTab,
                    ),
                  ],
                ),
              ),
            ),
    );
    return PrimaryScrollController(
      controller: feedTab ? _feedScroll : routeScroll,
      automaticallyInheritForPlatforms: feedTab
          ? const {}
          : const {
              TargetPlatform.android,
              TargetPlatform.iOS,
              TargetPlatform.fuchsia,
            },
      child: PopScope(
        // Back closes the drawer, then search, and only then leaves the app.
        canPop: !_drawerOpen && !(_isSearching && _selectedIndex == 0),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_drawerOpen) {
            _scaffoldKey.currentState?.closeDrawer();
          } else if (_isSearching) {
            _closeSearch();
          }
        },
        child: scaffold,
      ),
    );
  }

  /// [content] beside the navigation rail, led by [add]; [content] alone
  /// when there is no rail.
  Widget _besideRail(Widget? add, Widget content) {
    if (add == null) return content;
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        // Scrolls on the shortest screens instead of overflowing.
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: NavigationRail(
                  backgroundColor: cs.surfaceContainer,
                  // Four labelled tabs and the add button do not fit the
                  // height of a 360dp landscape phone; the selected tab
                  // keeps its name, the others their icons and tooltips.
                  labelType: NavigationRailLabelType.selected,
                  leading: SizedBox(width: 80, height: 48, child: add),
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _onItemTapped,
                  destinations: [
                    NavigationRailDestination(
                      icon: const Icon(Icons.list_outlined),
                      selectedIcon: const Icon(Icons.list),
                      label: Text(l10n.feedsTab),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.folder_outlined),
                      selectedIcon: const Icon(Icons.folder),
                      label: Text(l10n.foldersTab),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.bookmark_border),
                      selectedIcon: const Icon(Icons.bookmark),
                      label: Text(l10n.bookmarksTab),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.settings_outlined),
                      selectedIcon: const Icon(Icons.settings),
                      label: Text(l10n.settingsTab),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  /// Tab label style shrunk just enough that the longest label stays on one
  /// line in its slot: long words ("Yer İşaretleri") and large system text
  /// otherwise wrap or break mid-word. All tabs share the one size.
  WidgetStateProperty<TextStyle?> _fittedTabLabels(
    BuildContext context,
    List<String> labels,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final themed = NavigationBarTheme.of(context).labelTextStyle;
    TextStyle base(Set<WidgetState> states) {
      final style =
          themed?.resolve(states) ??
          theme.textTheme.labelMedium!.copyWith(
            color: states.contains(WidgetState.selected)
                ? cs.onSurface
                : cs.onSurfaceVariant,
          );
      return style;
    }

    // Five equal slots in a bar capped at 480dp, less the label's margin.
    final barWidth = math.min(MediaQuery.sizeOf(context).width, 480.0);
    final room = barWidth / 5 - 8;
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final label in labels) {
      // Measured in the selected (boldest) style.
      final painter = TextPainter(
        text: TextSpan(text: label, style: base({WidgetState.selected})),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    final factor = widest <= room ? 1.0 : room / widest;
    return WidgetStateProperty.resolveWith((states) {
      final style = base(states);
      if (factor == 1.0) return style;
      return style.copyWith(fontSize: (style.fontSize ?? 12) * factor);
    });
  }

  /// A bottom-bar tab. The bar counts the add button as a destination, so
  /// it would announce "Tab 4 of 5"; screen readers hear the real count.
  Widget _tab(int index, IconData icon, IconData selectedIcon, String label) {
    final position = MaterialLocalizations.of(
      context,
    ).tabLabel(tabIndex: index + 1, tabCount: 4);
    return Semantics(
      label: '$label\n$position',
      button: true,
      onTap: () => _onItemTapped(index),
      excludeSemantics: true,
      child: NavigationDestination(
        icon: Icon(icon),
        selectedIcon: Icon(selectedIcon),
        label: label,
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The app bar title, shrunk by up to a fifth when it would not fit beside
/// the actions (long category names), then cut with an ellipsis.
class _FittedTitle extends StatelessWidget {
  const _FittedTitle(this.title, {super.key});

  final String title;

  static const _minScale = 0.8;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = DefaultTextStyle.of(
          context,
        ).style.merge(const TextStyle(fontWeight: FontWeight.bold));
        final painter = TextPainter(
          text: TextSpan(text: title, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        final fits = width <= constraints.maxWidth;
        final scale = fits
            ? 1.0
            : math.max(_minScale, constraints.maxWidth / width);
        return Text(
          title,
          style: style.copyWith(fontSize: (style.fontSize ?? 22) * scale),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Virtual list descriptors — lightweight data objects used to build the feed
// list. Widgets are constructed by itemBuilder only when rows scroll into view.
// ---------------------------------------------------------------------------

/// Feed-tab overflow entries: marking the view read and keeping the
/// current search.
enum _FeedMenuAction { markRead, saveSearch }

/// Everything the feed tab's list renders from [FeedProvider]. Rows select
/// their own read/bookmark/offline state, so a notification that changes
/// none of these (sync stamps, status reloads) leaves the list alone.
typedef _FeedTabInputs = ({
  FeedDateGroups groups,
  bool isLoading,
  bool isOffline,
  bool hasItems,
  // Read by the empty state to explain an empty filtered list.
  ({String? category, bool sheetFilter, String search, bool unreadOnly})
  filters,
});

sealed class _FeedListEntry {
  const _FeedListEntry();
}

final class _HeaderEntry extends _FeedListEntry {
  final String label;
  const _HeaderEntry(this.label);
}

final class _ItemEntry extends _FeedListEntry {
  final FeedItem item;
  const _ItemEntry(this.item);
}

final class _WidgetEntry extends _FeedListEntry {
  final Widget child;
  const _WidgetEntry(this.child);
}

/// Compact floating refresh-progress pill for the mobile feed tab.
///
/// Pull-to-refresh has no persistent toolbar button, so while a pass runs
/// this pill shows `completed / total` above the list. Listens to the shared
/// [RefreshProgress] notifier — only the pill rebuilds per feed.
class _RefreshProgressPill extends StatelessWidget {
  const _RefreshProgressPill({required this.progress});

  final ValueListenable<RefreshProgress> progress;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RefreshProgress>(
      valueListenable: progress,
      builder: (context, value, _) {
        if (value.phase != RefreshPhase.refreshing || value.total == 0) {
          return const SizedBox.shrink();
        }
        return Center(
          child: Semantics(
            liveRegion: true,
            label: AppLocalizations.of(
              context,
            ).refreshingFeeds(value.completed, value.total),
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              elevation: 3,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: RefreshProgressCount(progress: value),
              ),
            ),
          ),
        );
      },
    );
  }
}
