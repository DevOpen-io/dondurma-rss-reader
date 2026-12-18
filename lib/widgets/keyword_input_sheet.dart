import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';
import '../services/bounded_regex_matcher.dart';
import '../services/feed_list_filter.dart';
import '../utils/motion.dart';

class KeywordInputSheet extends StatefulWidget {
  final String title;
  final List<String> initialKeywords;
  final Function(List<String>) onSave;
  final VoidCallback onReset;

  const KeywordInputSheet({
    super.key,
    required this.title,
    required this.initialKeywords,
    required this.onSave,
    required this.onReset,
  });

  @override
  State<KeywordInputSheet> createState() => _KeywordInputSheetState();
}

class _KeywordInputSheetState extends State<KeywordInputSheet> {
  late List<String> _keywords;
  final TextEditingController _controller = TextEditingController();
  bool _fieldFocused = false;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _keywords = List.from(widget.initialKeywords);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addKeyword() {
    final input = _controller.text.trim();
    if (input.isNotEmpty) {
      final rules = KeywordRule.split(input);
      // A rule that does not compile stays in the field to be fixed.
      if (rules.any((r) => KeywordRule.tryParse(r) == null)) {
        setState(() => _invalid = true);
        return;
      }
      final newWords = rules.where((s) => !_keywords.contains(s));
      setState(() {
        _invalid = false;
        _keywords.addAll(newWords);
      });
      _controller.clear();
    }
  }

  void _removeKeyword(String keyword) {
    setState(() => _keywords.remove(keyword));
  }

  /// Puts a stored rule back into the field to be fixed; it leaves the list
  /// until it is added again.
  void _editKeyword(String keyword) {
    setState(() {
      _keywords.remove(keyword);
      _invalid = false;
    });
    _controller.text = keyword;
  }

  /// A saved rule that cannot apply (does not compile) or is paused (ran
  /// past its time budget) keeps its text and says so; tapping it moves it
  /// into the field for editing.
  Widget _chip(String keyword, AppLocalizations l10n, ColorScheme cs) {
    final status = KeywordRule.statusOf(keyword);
    if (status == KeywordRuleStatus.active) {
      return Chip(
        label: Text(keyword),
        onDeleted: () => _removeKeyword(keyword),
        deleteIcon: const Icon(Icons.cancel, size: 18),
        visualDensity: VisualDensity.compact,
      );
    }
    final message = status == KeywordRuleStatus.invalid
        ? l10n.keywordRuleInvalidStored
        : l10n.keywordRuleTooSlow;
    return Tooltip(
      message: message,
      child: Semantics(
        hint: message,
        child: InputChip(
          avatar: Icon(
            status == KeywordRuleStatus.invalid
                ? Icons.error_outline
                : Icons.hourglass_disabled,
            size: 18,
            color: cs.error,
          ),
          label: Text(keyword),
          side: BorderSide(color: cs.error),
          onPressed: () => _editKeyword(keyword),
          onDeleted: () => _removeKeyword(keyword),
          deleteIcon: const Icon(Icons.cancel, size: 18),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      // max(keyboard, nav bar) — edge-to-edge bottom inset, see filter sheet.
      padding: EdgeInsets.only(
        bottom: math.max(
          keyboardHeight,
          MediaQuery.viewPaddingOf(context).bottom,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Title row
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.label_off_rounded,
                    color: cs.onPrimaryContainer,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          // Input row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: AnimatedContainer(
              duration: motionDuration(
                context,
                const Duration(milliseconds: 200),
              ),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _fieldFocused
                      ? cs.primary
                      : cs.outlineVariant.withValues(alpha: 0.4),
                  width: _fieldFocused ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  Icon(
                    Icons.label_rounded,
                    size: 18,
                    color: _fieldFocused ? cs.primary : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Focus(
                      onFocusChange: (f) => setState(() => _fieldFocused = f),
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.done,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: InputDecoration.collapsed(
                          hintText: l10n.excludedKeywordsHint,
                          hintStyle: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.normal,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.55),
                          ),
                        ),
                        onChanged: (_) {
                          if (_invalid) setState(() => _invalid = false);
                        },
                        onSubmitted: (_) => _addKeyword(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (_, val, _) {
                        final hasText = val.text.trim().isNotEmpty;
                        return AnimatedOpacity(
                          duration: motionDuration(
                            context,
                            const Duration(milliseconds: 160),
                          ),
                          opacity: hasText ? 1.0 : 0.35,
                          child: FilledButton(
                            onPressed: hasText ? _addKeyword : null,
                            style: FilledButton.styleFrom(
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: Text(l10n.addKeyword),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              _invalid ? l10n.invalidKeywordRule : l10n.keywordRulesHelp,
              style: theme.textTheme.bodySmall?.copyWith(
                color: _invalid ? cs.error : cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Chips or empty state
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _keywords.isNotEmpty
                  // Rule states change as budgeted patterns are matched.
                  ? ValueListenableBuilder<int>(
                      valueListenable: BoundedRegexMatcher.instance.version,
                      builder: (context, _, _) => Wrap(
                        spacing: 8.0,
                        runSpacing: 8.0,
                        children: _keywords
                            .map((keyword) => _chip(keyword, l10n, cs))
                            .toList(),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        l10n.noKeywordsAdded,
                        style: TextStyle(
                          color: cs.onSurface.withValues(alpha: 0.5),
                          fontStyle: FontStyle.italic,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          // Action row
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(
                top: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
            ),
            child: Row(
              children: [
                TextButton(
                  onPressed: () {
                    widget.onReset();
                    Navigator.of(context).pop();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: cs.error,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  child: Text(l10n.reset),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: cs.onSurfaceVariant,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  child: Text(l10n.cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    _addKeyword();
                    // An invalid rule in the field stays open to be fixed,
                    // never silently dropped.
                    if (_invalid) return;
                    widget.onSave(_keywords);
                    Navigator.of(context).pop();
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(l10n.save),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
