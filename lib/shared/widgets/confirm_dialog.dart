import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

part 'confirm_dialog.style.g.dart';

/// A yes / no question (T6.4): Cancel, and [action] in ink — or, when
/// [danger], in the `behind` colour on an outlined pill. True for [action].
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  String cancel = 'Cancel',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (c) => ConfirmDialog(
          title: title,
          body: body,
          action: action,
          cancel: cancel,
          danger: danger,
        ),
  );
  return ok == true;
}

/// A titled dialog with a body and a confirm and cancel button.
class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    required this.body,
    required this.action,
    this.cancel = 'Cancel',
    this.danger = false,
  });

  final String title, body, action, cancel;
  final bool danger;

  @override
  Widget build(BuildContext context) => AppDialog(
    title: title,
    body: body,
    actions: [
      DialogAction(cancel, onTap: () => Navigator.pop(context, false)),
      DialogAction(
        action,
        onTap: () => Navigator.pop(context, true),
        ink: !danger,
        danger: danger,
      ),
    ],
  );
}

/// One pill along a dialog's foot. [ink] fills it; [danger] draws the label
/// in the `behind` colour on an outline. A null [onTap] greys it out.
class DialogAction {
  const DialogAction(
    this.label, {
    required this.onTap,
    this.ink = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool ink, danger;
}

/// The one dialog look (T9.3): surface fill, radius 22, a section title, an
/// optional muted [body] and [content] (a field, a choice), then 44-tall
/// stadium pills — side by side for two, stacked for more.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.body,
    this.content,
    required this.actions,
    this.maxWidth = ConfirmDialogStyle.maxWidth,
  });

  final String title;
  final String? body;
  final Widget? content;
  final List<DialogAction> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(DialogAction a) {
      final on = a.onTap != null;
      final ink = a.ink && !a.danger;
      final text = ink ? p.onInverse : (a.danger ? p.behind : p.text);
      return Material(
        color:
            ink
                ? (on ? p.inverse : p.inverse.withValues(alpha: .35))
                : Colors.transparent,
        shape: StadiumBorder(
          side:
              ink
                  ? BorderSide.none
                  : BorderSide(color: ConfirmDialogStyle.pillStroke(p)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: a.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: ConfirmDialogStyle.pillMinHeight,
            ),
            child: Center(
              child: Padding(
                padding: ConfirmDialogStyle.pillPadding,
                child: Text(
                  a.label,
                  textAlign: TextAlign.center,
                  style: ConfirmDialogStyle.pillLabel(
                    AppStyle.of(context),
                  ).copyWith(color: on ? text : text.withValues(alpha: .5)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: ConfirmDialogStyle.fill(p),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ConfirmDialogStyle.radius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SingleChildScrollView(
          padding: ConfirmDialogStyle.padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: ConfirmDialogStyle.titleText(
                    AppStyle.of(context),
                  ).copyWith(color: ConfirmDialogStyle.titleInk(p)),
                ),
              ),
              if (body != null) ...[
                const SizedBox(height: ConfirmDialogStyle.bodyGap),
                Text(
                  body!,
                  style: ConfirmDialogStyle.bodyText(
                    AppStyle.of(context),
                  ).copyWith(color: ConfirmDialogStyle.bodyInk(p)),
                ),
              ],
              if (content != null) ...[
                const SizedBox(height: ConfirmDialogStyle.contentGap),
                content!,
              ],
              const SizedBox(height: ConfirmDialogStyle.actionsGap),
              if (actions.length <= 2)
                Row(
                  spacing: ConfirmDialogStyle.pillGap,
                  children: [for (final a in actions) Expanded(child: pill(a))],
                )
              else
                Column(
                  spacing: ConfirmDialogStyle.pillGap,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final a in actions) pill(a)],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
