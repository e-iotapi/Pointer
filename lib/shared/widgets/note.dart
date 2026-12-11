import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// A small muted paragraph under a group.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
    child: Text(
      text,
      style: AppStyle.of(context).text.caption.copyWith(
        fontSize: 11,
        height: 1.45,
        color: AppPalette.of(context).textMuted,
      ),
    ),
  );
}
