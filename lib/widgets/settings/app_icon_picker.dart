import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_icon_service.dart';
import '../../utils/app_toast.dart';
import '../../utils/motion.dart';
import '../../utils/platform_caps.dart';
import 'settings_widgets.dart';

/// Settings section to pick the launcher icon: a grid of previews. Renders
/// nothing where the icon cannot change (Windows, Linux, web, iOS devices
/// without alternate icons).
class AppIconPicker extends StatefulWidget {
  const AppIconPicker({this.service, super.key});

  /// Defaults to [AppIconService.instance].
  final AppIconService? service;

  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  late final AppIconService _service =
      widget.service ?? AppIconService.instance;
  late final Future<bool> _supported = _service.isSupported();

  /// The icon being applied; shown as selected until the platform answers.
  String? _pending;

  Future<void> _select(String id) async {
    final settings = context.read<SettingsProvider>();
    // The selected icon is applied again too: after a reset Hive says
    // "default" while the launcher may still show a theme.
    if (_pending != null) return;
    final failed = AppLocalizations.of(context).appIconChangeFailed;
    setState(() => _pending = id);
    final ok = await settings.changeAppIcon(id, _service);
    if (!mounted) return;
    setState(() => _pending = null);
    if (!ok) showAppToast(failed, type: AppToastType.error);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _supported,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        final l10n = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final selected =
            _pending ??
            context.select<SettingsProvider, String>((s) => s.appIcon);
        final note = PlatformCaps.isAndroid
            ? l10n.appIconNoteAndroid
            : PlatformCaps.isMacOS
            ? l10n.appIconNoteMacos
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSectionTitle(title: l10n.appIcon),
            SettingsCard(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(8, 12, 8, note == null ? 12 : 4),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // One row when there is room (desktop), else 3 × 3.
                      final columns = constraints.maxWidth >= 9 * 88
                          ? appIconIds.length
                          : 3;
                      return Column(
                        children: [
                          for (var i = 0; i < appIconIds.length; i += columns)
                            Row(
                              children: [
                                for (final id
                                    in appIconIds.skip(i).take(columns))
                                  Expanded(
                                    child: _IconTile(
                                      id: id,
                                      label: _label(l10n, id),
                                      selected: id == selected,
                                      busy: id == _pending,
                                      onTap: () => _select(id),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Text(
                      note,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  static String _label(AppLocalizations l10n, String id) => switch (id) {
    'disco' => l10n.appIconDisco,
    'melting' => l10n.appIconMelting,
    'midnight' => l10n.appIconMidnight,
    'winter' => l10n.appIconWinter,
    'summer' => l10n.appIconSummer,
    'breaking_news' => l10n.appIconBreakingNews,
    'pastel' => l10n.appIconPastel,
    'retro_8bit' => l10n.appIconRetro,
    _ => l10n.appIconDefault,
  };
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.id,
    required this.label,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final String id;
  final String label;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  static const _icon = 60.0;
  static const _gap = 3.0;
  static const _ring = 2.5;
  // iOS-style corner ratio, as the launcher icons themselves use.
  static const _radius = _icon * 0.2237;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const outer = _icon + 2 * (_gap + _ring);
    // One node per icon: "Disco, selected, button".
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: outer,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: motionDuration(
                        context,
                        const Duration(milliseconds: 180),
                      ),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.all(_gap),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          _radius + _gap + _ring,
                        ),
                        border: Border.all(
                          width: _ring,
                          color: selected ? scheme.primary : Colors.transparent,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(_radius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              'assets/app_icons/$id.png',
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.medium,
                            ),
                            if (busy)
                              ColoredBox(
                                color: Colors.black.withValues(alpha: 0.35),
                                child: const Center(
                                  child: SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (selected && !busy)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.surfaceContainerLow,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.check_rounded,
                            size: 13,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
