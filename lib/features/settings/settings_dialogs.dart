import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:flutter/material.dart';

/// Settings › rename a profile. The typed name, untrimmed; null on Cancel.
Future<String?> showRenameProfileDialog(
  BuildContext context, {
  required int index,
  required String currentName,
}) => showDialog<String>(
  context: context,
  builder:
      (c) => _OwnedField(
        text: currentName,
        builder:
            (controller, _) => AppDialog(
              title: 'Name profile $index',
              content: TextField(
                controller: controller,
                autofocus: true,
                maxLength: 9,
                style: appFieldStyle(AppPalette.of(c)),
                cursorColor: AppPalette.of(c).text,
                decoration: appFieldDecoration(
                  AppPalette.of(c),
                  helper: 'Nine letters at most',
                ),
                onSubmitted: (t) => Navigator.pop(c, t),
              ),
              actions: [
                DialogAction('Cancel', onTap: () => Navigator.pop(c)),
                DialogAction(
                  'Save',
                  onTap: () => Navigator.pop(c, controller.text),
                  ink: true,
                ),
              ],
            ),
      ),
);

/// Settings › import from the old site. The pasted text; null on Cancel.
Future<String?> showImportOldSiteDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder:
          (c) => _OwnedField(
            builder:
                (controller, setDialog) => AppDialog(
                  title: 'Import from old site',
                  content: TextField(
                    controller: controller,
                    maxLines: 8,
                    onChanged: (_) => setDialog(() {}),
                    style: appFieldStyle(AppPalette.of(c)),
                    cursorColor: AppPalette.of(c).text,
                    decoration: appFieldDecoration(
                      AppPalette.of(c),
                      hint: 'Paste the JSON copied from the old site',
                    ),
                  ),
                  actions: [
                    DialogAction('Cancel', onTap: () => Navigator.pop(c)),
                    DialogAction(
                      'Import',
                      // Disabled while empty, not a silent no-op (BUG-44).
                      onTap:
                          controller.text.trim().isEmpty
                              ? null
                              : () => Navigator.pop(c, controller.text),
                      ink: true,
                    ),
                  ],
                ),
          ),
    );

/// Settings › report a problem. The picked type and trimmed message; null
/// unless Send was tapped.
Future<({String type, String message})?> showReportProblemDialog(
  BuildContext context,
) {
  var type = 'Bug';
  const types = ['Bug', 'Missing course', 'Suggestion'];
  return showDialog<({String type, String message})>(
    context: context,
    builder:
        (c) => _OwnedField(
          builder:
              (controller, setDialog) => AppDialog(
                title: 'Report a problem',
                body: 'Sent with your email so a reply is possible.',
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in types)
                          PillButton(
                            label: t,
                            selected: type == t,
                            onPressed: () => setDialog(() => type = t),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: controller,
                      maxLines: 5,
                      maxLength: 2000,
                      style: appFieldStyle(AppPalette.of(c)),
                      cursorColor: AppPalette.of(c).text,
                      decoration: appFieldDecoration(
                        AppPalette.of(c),
                        hint: 'What went wrong, or which course is missing?',
                      ),
                    ),
                  ],
                ),
                actions: [
                  DialogAction('Cancel', onTap: () => Navigator.pop(c)),
                  DialogAction(
                    'Send',
                    onTap:
                        () => Navigator.pop(c, (
                          type: type,
                          message: controller.text.trim(),
                        )),
                    ink: true,
                  ),
                ],
              ),
        ),
  );
}

/// Owns a dialog's field controller, so it is disposed with the route and
/// not while the close animation still builds the field.
class _OwnedField extends StatefulWidget {
  const _OwnedField({this.text, required this.builder});

  final String? text;
  final Widget Function(TextEditingController, StateSetter) builder;

  @override
  State<_OwnedField> createState() => _OwnedFieldState();
}

class _OwnedFieldState extends State<_OwnedField> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller, setState);
}
