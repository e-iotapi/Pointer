import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

part 'note.style.g.dart';

/// A small muted paragraph under a group.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: NoteStyle.padding,
    child: Text(
      text,
      style: NoteStyle.text(
        AppStyle.of(context),
      ).copyWith(height: 1.45, color: NoteStyle.ink(AppPalette.of(context))),
    ),
  );
}
