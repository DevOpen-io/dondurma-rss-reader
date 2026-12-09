import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/saved_search.dart';
import '../providers/feed_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_toast.dart';
import 'adaptive_dialog.dart';
import 'folders/feed_action_sheet.dart' show FolderActionTile;
import 'app_field_decoration.dart';

/// Asks for a name and keeps the current search — query, scope and
/// filters — as a saved search (#71).
Future<void> saveCurrentSearch(BuildContext context) {
  final search = context.read<FeedProvider>().currentSearch('');
  return _askName(context, search.rename(search.query), isNew: true);
}

Future<void> _askName(
  BuildContext context,
  SavedSearch search, {
  required bool isNew,
}) async {
  final settings = context.read<SettingsProvider>();
  final l10n = AppLocalizations.of(context);
  final name = await showAdaptiveSheet<String>(
    context,
    _SearchNameDialog(initialName: search.name, isNew: isNew),
  );
  if (name == null) return;
  final saving = settings.saveSearch(
    search.rename(name.trim().isEmpty ? search.query : name.trim()),
  );
  // A new search lands in a list the user may not be looking at. The
  // provider holds it as soon as saveSearch returns; the disk write follows.
  if (isNew) showAppToast(l10n.searchSaved, type: AppToastType.success);
  await saving;
}

class _SearchNameDialog extends StatefulWidget {
  final String initialName;
  final bool isNew;

  const _SearchNameDialog({required this.initialName, required this.isNew});

  @override
  State<_SearchNameDialog> createState() => _SearchNameDialogState();
}

class _SearchNameDialogState extends State<_SearchNameDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ActionSheet(
      title: Text(widget.isNew ? l10n.saveSearch : l10n.rename),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: const TextStyle(fontSize: 15),
        decoration: appFieldDecoration(Theme.of(context).colorScheme).copyWith(
          hintText: l10n.savedSearchName,
          prefixIcon: const Icon(Icons.saved_search, size: 20),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// The saved searches as a list section: a tap runs one; a long press or a
/// right click offers rename and delete. Nothing when there are none.
class SavedSearchList extends StatelessWidget {
  final ValueChanged<SavedSearch> onOpen;
  final Widget Function(BuildContext context, String title) header;

  const SavedSearchList({
    super.key,
    required this.onOpen,
    required this.header,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final searches = context.select<SettingsProvider, List<SavedSearch>>(
      (s) => s.savedSearches,
    );
    if (searches.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(context, l10n.savedSearches),
        for (final search in searches)
          GestureDetector(
            onSecondaryTap: () => _showActions(context, search),
            child: ListTile(
              leading: const Icon(Icons.saved_search, size: 20),
              minLeadingWidth: 20,
              title: Text(
                search.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => onOpen(search),
              onLongPress: () => _showActions(context, search),
            ),
          ),
      ],
    );
  }

  /// Titled with the search it acts on, laid out like the folder sheet.
  void _showActions(BuildContext context, SavedSearch search) {
    final l10n = AppLocalizations.of(context);
    showAdaptiveSheet<void>(
      context,
      Builder(
        builder: (sheetCtx) {
          final cs = Theme.of(sheetCtx).colorScheme;
          final tt = Theme.of(sheetCtx).textTheme;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.saved_search,
                          size: 20,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          search.name,
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        FolderActionTile(
                          icon: Icons.edit_outlined,
                          label: l10n.rename,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            _askName(context, search, isNew: false);
                          },
                        ),
                        Divider(
                          height: 1,
                          indent: 16,
                          color: cs.outline.withValues(alpha: 0.2),
                        ),
                        FolderActionTile(
                          icon: Icons.delete_outline,
                          label: l10n.delete,
                          color: cs.error,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            context.read<SettingsProvider>().removeSavedSearch(
                              search,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
