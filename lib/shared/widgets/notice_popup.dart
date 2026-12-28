import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:flutter/material.dart';

/// Maps a [NoticeKind] to its [TagBadge] tone.
TagTone noticeKindTone(NoticeKind kind) => switch (kind) {
  NoticeKind.news => TagTone.official,
  NoticeKind.update => TagTone.updated,
  NoticeKind.alert => TagTone.yours,
  NoticeKind.request => TagTone.confirm,
};

/// A modal notice dialog built strictly on the existing kit (`AppDialog`,
/// `TagBadge`, `DialogAction`).
class NoticePopup extends StatelessWidget {
  const NoticePopup({
    super.key,
    required this.title,
    this.body,
    required this.tag,
    this.tone = TagTone.official,
    this.buttons = const [],
    this.onAction,
    this.onDismiss,
  });

  /// Builds a [NoticePopup] from a [NoticeItem].
  factory NoticePopup.fromItem(
    NoticeItem item, {
    Key? key,
    void Function(NoticeButton button)? onAction,
    VoidCallback? onDismiss,
  }) => NoticePopup(
    key: key,
    title: item.title,
    body: item.body.isEmpty ? null : item.body,
    tag: item.kind.name,
    tone: noticeKindTone(item.kind),
    buttons: item.buttons,
    onAction: onAction,
    onDismiss: onDismiss,
  );

  final String title;
  final String? body;
  final String tag;
  final TagTone tone;
  final List<NoticeButton> buttons;
  final void Function(NoticeButton button)? onAction;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final safeBtns = [
      for (final b in buttons)
        if (safeNoticeButton(b) case final s?) s,
    ].take(noticeMaxButtons).toList();
    final hasButtons = safeBtns.isNotEmpty;
    return AppDialog(
      title: title,
      body: body,
      content: Align(
        alignment: Alignment.centerLeft,
        child: TagBadge(tag, tone: tone),
      ),
      actions: [
        DialogAction(
          'Dismiss',
          ink: !hasButtons,
          onTap: onDismiss ?? () => Navigator.of(context).pop(null),
        ),
        for (var i = 0; i < safeBtns.length; i++)
          DialogAction(
            safeBtns[i].label,
            ink: i == safeBtns.length - 1,
            onTap:
                onAction != null
                    ? () => onAction!(safeBtns[i])
                    : () => Navigator.of(context).pop(safeBtns[i]),
          ),
      ],
    );
  }
}

/// Shows [notice] as a barrier-dismissible dialog. Returns the tapped
/// [NoticeButton], or `null` when dismissed (including barrier tap). With
/// [track] it counts `notice_shown` and `notice_action` (no ids or text).
Future<NoticeButton?> showNoticePopup(
  BuildContext context, {
  required NoticeItem notice,
  NavigatorState? navigator,
  bool track = true,
  Telemetry? sink,
}) async {
  final nav = navigator ?? Navigator.of(context);
  if (track) {
    TelemetryFunnels.noticeShown(
      kind: notice.kind.name,
      prio: notice.prio.name,
      hasButton: notice.buttons.any((b) => safeNoticeButton(b) != null),
      sink: sink,
    );
  }
  final shown = Stopwatch()..start();
  var viaButton = false;
  final tapped = await nav.push<NoticeButton?>(
    DialogRoute<NoticeButton?>(
      context: nav.overlay?.context ?? context,
      barrierDismissible: true,
      builder:
          (dialogContext) => NoticePopup.fromItem(
            notice,
            onDismiss: () {
              viaButton = true;
              Navigator.of(dialogContext).pop(null);
            },
            onAction: (b) => Navigator.of(dialogContext).pop(b),
          ),
    ),
  );
  if (track) {
    TelemetryFunnels.noticeAction(
      tapped != null
          ? 'cta'
          : viaButton
          ? 'dismiss_btn'
          : 'dismiss_outside',
      shown.elapsed,
      sink,
    );
  }
  return tapped;
}
