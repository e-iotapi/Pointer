import 'package:cgpa_calculator/core/grading/eval_import.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The dashed mint drop zone: upload many courses' schemes as JSON.
/// The Paste JSON dialog: the text, or null on Cancel.
Future<String?> pasteJson(BuildContext context, String hint) async {
  final c = TextEditingController();
  final text = await showDialog<String>(
    context: context,
    builder:
        (context) => AppDialog(
          title: 'Paste JSON',
          maxWidth: 520,
          content: TextField(
            controller: c,
            maxLines: 12,
            minLines: 6,
            style: appFieldStyle(AppPalette.of(context)),
            cursorColor: AppPalette.of(context).text,
            decoration: appFieldDecoration(AppPalette.of(context), hint: hint),
          ),
          actions: [
            DialogAction('Cancel', onTap: () => Navigator.pop(context)),
            DialogAction(
              'Preview',
              onTap: () => Navigator.pop(context, c.text),
              ink: true,
            ),
          ],
        ),
  );
  // Not disposed here: the closing dialog still draws the field. It has no
  // listeners left, so it is simply collected.
  return text;
}

/// Choose a file or Paste, for a bulk JSON upload.
class DropZone extends StatelessWidget {
  const DropZone({
    super.key,
    required this.onFile,
    required this.onPaste,
    this.title = 'Upload schemes as JSON',
    this.body =
        'Many courses at once. You see every change before anything is '
            'written.',
  });
  final VoidCallback onFile, onPaste;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return DashedOutline(
      color: p.hero,
      radius: 22,
      width: 2,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: p.hero.withValues(alpha: 0.34),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          children: [
            Icon(Icons.upload_file_rounded, color: p.text),
            const SizedBox(height: 6),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TypeScale.body.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TypeScale.caption.copyWith(height: 1.45, color: p.text),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                PillButton(
                  label: 'Choose a file',
                  icon: Icons.upload_file_rounded,
                  selected: true,
                  onPressed: onFile,
                ),
                PillButton(label: 'Paste', onPressed: onPaste),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The EXTRACTION PROMPT card: Copy, what it is for, and a quoted preview
/// that Show opens.
class UploadCard extends StatefulWidget {
  const UploadCard({
    super.key,
    this.prompt = evalPrompt,
    this.quote =
        '“Read every attached course handout and return one JSON object…”',
    this.use =
        'Paste this into any AI tool along with the handout PDFs. It states '
            'the exact shape this page accepts, so what comes back uploads '
            'without hand-editing.',
    this.after =
        'Handouts differ per professor, so extraction is the messy part, not '
            'the upload. The preview still shows every change before anything is '
            'written.',
  });

  /// The prompt copied and shown; [quote] stands for it while closed.
  final String prompt, quote;

  /// What the prompt is for, and the note under it.
  final String use, after;

  @override
  State<UploadCard> createState() => _UploadCardState();
}

class _UploadCardState extends State<UploadCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final caption = TypeScale.caption.copyWith(
      height: 1.45,
      color: p.textMuted,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'EXTRACTION PROMPT',
                  style: TypeScale.label.copyWith(
                    color: p.textMuted,
                    letterSpacing: 1,
                  ),
                ),
              ),
              PillButton(
                label: 'Copy',
                icon: Icons.copy_rounded,
                selected: true,
                height: 30,
                padding: 12,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: widget.prompt));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(
                      const SnackBar(content: Text('Prompt copied.')),
                    );
                },
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(widget.use, style: caption),
          const SizedBox(height: Space.sm),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            decoration: BoxDecoration(
              color: p.surfaceSunken,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_open)
                  SelectableText(
                    widget.prompt,
                    style: TypeScale.caption.copyWith(height: 1.5),
                  )
                else
                  Text(
                    widget.quote,
                    style: TypeScale.caption.copyWith(
                      fontStyle: FontStyle.italic,
                      color: p.text,
                    ),
                  ),
                TextLink(
                  _open ? 'Hide' : 'Show',
                  onTap: () => setState(() => _open = !_open),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(widget.after, style: caption),
        ],
      ),
    );
  }
}
