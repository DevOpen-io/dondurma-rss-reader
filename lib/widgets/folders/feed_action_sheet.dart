import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/feed_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../services/feed_refresh.dart';
import '../../utils/motion.dart';
import 'feed_health.dart';

class FeedActionSheet extends StatelessWidget {
  const FeedActionSheet({
    super.key,
    required this.subUrl,
    required this.onMove,
    required this.onEdit,
    required this.onDelete,
  });

  final String subUrl;
  final VoidCallback onMove;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  String _domain(String url) {
    try {
      return Uri.parse(url).host.replaceFirst('www.', '');
    } catch (_) {
      return url;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sp = context.watch<SubscriptionProvider>();
    final matches = sp.subscriptions.where((s) => s.url == subUrl);
    if (matches.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).pop();
      });
      return const SizedBox.shrink();
    }
    final sub = matches.first;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);
    final feedError = context.watch<FeedProvider>().feedErrorFor(subUrl);
    final isDuplicate = sp.duplicateFeedUrls.contains(subUrl);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sub.name,
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _domain(sub.url),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isDuplicate || feedError != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isDuplicate)
                      _WarningRow(
                        icon: Icons.copy_rounded,
                        text: l10n.duplicateSubscription,
                      ),
                    if (feedError == emptyFeedCode)
                      _WarningRow(
                        icon: Icons.info_outline_rounded,
                        text: feedHealthText(l10n, feedError!),
                      )
                    else if (feedError != null)
                      _WarningRow(
                        icon: Icons.error_outline_rounded,
                        text: l10n.lastFetchFailed(
                          feedHealthText(l10n, feedError),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  // One switch node named by the row for screen readers;
                  // a tap anywhere on the row toggles it. The transparent
                  // Material paints the ripple above the tinted container.
                  Semantics(
                    toggled: sub.notificationsEnabled,
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        leading: Icon(
                          sub.notificationsEnabled
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          size: 20,
                          color: sub.notificationsEnabled
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        title: Text(
                          l10n.feedNotifications,
                          style: tt.bodyMedium,
                        ),
                        trailing: ExcludeSemantics(
                          child: Switch(
                            value: sub.notificationsEnabled,
                            onChanged: (_) => context
                                .read<SubscriptionProvider>()
                                .toggleFeedNotifications(sub.url),
                          ),
                        ),
                        onTap: () => context
                            .read<SubscriptionProvider>()
                            .toggleFeedNotifications(sub.url),
                      ),
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    color: cs.outline.withValues(alpha: 0.2),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        Icon(
                          sub.fullTextEnabled == true
                              ? Icons.article
                              : Icons.article_outlined,
                          size: 20,
                          color: sub.fullTextEnabled == true
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        // Loose label + flex-2 chips: the label takes only
                        // what it needs; the chips get two thirds of the
                        // remaining width and wrap past that.
                        Flexible(
                          child: Text(
                            l10n.fullTextToggle,
                            style: tt.bodyMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Flexible(
                          flex: 2,
                          child: SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              spacing: 6,
                              alignment: WrapAlignment.end,
                              children: [
                                _FullTextChip(
                                  label: l10n.fullTextDefault,
                                  isSelected: sub.fullTextEnabled == null,
                                  onTap: () => context
                                      .read<SubscriptionProvider>()
                                      .setFullTextMode(sub.url, null),
                                  colorScheme: cs,
                                ),
                                _FullTextChip(
                                  label: l10n.fullTextOn,
                                  isSelected: sub.fullTextEnabled == true,
                                  onTap: () => context
                                      .read<SubscriptionProvider>()
                                      .setFullTextMode(sub.url, true),
                                  colorScheme: cs,
                                ),
                                _FullTextChip(
                                  label: l10n.fullTextOff,
                                  isSelected: sub.fullTextEnabled == false,
                                  onTap: () => context
                                      .read<SubscriptionProvider>()
                                      .setFullTextMode(sub.url, false),
                                  colorScheme: cs,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    color: cs.outline.withValues(alpha: 0.2),
                  ),
                  // How often automatic refreshes fetch this feed (#68).
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_outlined,
                          size: 20,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        // Same split as the full-text row: a loose label,
                        // two thirds of the rest for the choice.
                        Flexible(
                          child: Text(
                            l10n.refreshInterval,
                            style: tt.bodyMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          flex: 2,
                          child: DropdownButton<int?>(
                            value: sub.refreshIntervalMinutes,
                            isExpanded: true,
                            alignment: AlignmentDirectional.centerEnd,
                            underline: const SizedBox.shrink(),
                            borderRadius: BorderRadius.circular(12),
                            items: [
                              for (final (minutes, label) in [
                                (null, l10n.refreshIntervalDefault),
                                (60, l10n.refreshEveryHour),
                                (360, l10n.refreshEvery6Hours),
                                (1440, l10n.refreshDaily),
                              ])
                                DropdownMenuItem(
                                  value: minutes,
                                  child: Text(
                                    label,
                                    style: tt.bodyMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (minutes) => context
                                .read<SubscriptionProvider>()
                                .setRefreshInterval(sub.url, minutes),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  FolderActionTile(
                    icon: Icons.drive_file_move_outline,
                    label: l10n.moveToFolder,
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: onMove,
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    color: cs.outline.withValues(alpha: 0.2),
                  ),
                  FolderActionTile(
                    icon: Icons.edit_outlined,
                    label: l10n.editFeed,
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: onEdit,
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    color: cs.outline.withValues(alpha: 0.2),
                  ),
                  FolderActionTile(
                    icon: Icons.delete_outline,
                    label: l10n.deleteFeed,
                    color: cs.error,
                    onTap: onDelete,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _WarningRow extends StatelessWidget {
  const _WarningRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 15, color: cs.onErrorContainer),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onErrorContainer),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _FullTextChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final ColorScheme colorScheme;

  const _FullTextChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        // Visual chip stays compact; the padded hit area reaches 48dp.
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: AnimatedContainer(
          duration: motionDuration(context, const Duration(milliseconds: 200)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(20),
            border: isSelected
                ? null
                : Border.all(color: colorScheme.outline.withValues(alpha: 0.2)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isSelected ? colorScheme.onPrimary : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class FolderActionTile extends StatelessWidget {
  const FolderActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final effectiveColor = color ?? cs.onSurface;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: effectiveColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: effectiveColor),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
