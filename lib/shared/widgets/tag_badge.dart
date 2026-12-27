import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'tag_badge.style.g.dart';

/// The colouring of a tag badge.
enum TagTone { official, yours, updated, fromParts, dropped, confirm }

/// A source or state tag (`.tier`, `.src`, §3.9): "OFFICIAL", "YOURS",
/// "UPDATED", "FROM PARTS", "DROPPED".
class TagBadge extends StatelessWidget {
  const TagBadge(this.text, {super.key, this.tone = TagTone.official});
  final String text;
  final TagTone tone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: TagBadgeStyle.height,
      padding: TagBadgeStyle.padding,
      decoration: BoxDecoration(
        color: TagBadgeStyle.fill(p, tone),
        borderRadius: BorderRadius.circular(TagBadgeStyle.radius),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text.toUpperCase(),
          style: TagBadgeStyle.label(
            AppStyle.of(context),
          ).copyWith(color: TagBadgeStyle.ink(p, tone)),
        ),
      ),
    );
  }
}
