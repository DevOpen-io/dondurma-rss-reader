import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_localizations.dart';
import '../models/feed_item.dart';
import 'app_toast.dart';
import 'platform_caps.dart';

/// Where an iPad anchors the share sheet, which does not open without it:
/// the visible area of [context]'s widget.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// Shares [item]'s link with the platform-appropriate mechanism.
///
/// Mobile opens the system share sheet. Desktop has no share sheet — the
/// link goes to the clipboard with a toast confirmation instead.
Future<void> shareArticleLink(BuildContext context, FeedItem item) async {
  if (PlatformCaps.supportsShareSheet) {
    await SharePlus.instance.share(
      ShareParams(
        text: item.link,
        subject: item.title,
        sharePositionOrigin: shareOriginOf(context),
      ),
    );
    return;
  }
  await Clipboard.setData(ClipboardData(text: item.link));
  if (context.mounted) {
    showAppToast(
      AppLocalizations.of(context).linkCopiedToClipboard,
      type: AppToastType.success,
    );
  }
}
