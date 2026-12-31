import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'retired_tag.style.g.dart';

/// "Retired", beside a course the catalogue no longer offers, or another
/// [label] that sets a course apart ("Replaced"). The word carries it; the
/// outline only sets it apart from the title.
class RetiredTag extends StatelessWidget {
  const RetiredTag({super.key, this.label = 'Retired'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: RetiredTagStyle.padding,
      decoration: BoxDecoration(
        color: RetiredTagStyle.fill(p),
        border: Border.all(color: RetiredTagStyle.stroke(p)),
        borderRadius: BorderRadius.circular(
          RetiredTagStyle.radius(AppStyle.of(context)),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: RetiredTagStyle.label(
          AppStyle.of(context),
        ).copyWith(color: RetiredTagStyle.ink(p)),
      ),
    );
  }
}
