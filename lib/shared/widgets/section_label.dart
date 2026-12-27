import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

part 'section_label.style.g.dart';

/// "PEOPLE", "OWNER ONLY": the small caps above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: SectionLabelStyle.padding,
    child: Text(
      text.toUpperCase(),
      style: SectionLabelStyle.label(
        AppStyle.of(context),
      ).copyWith(color: SectionLabelStyle.ink(AppPalette.of(context))),
    ),
  );
}
