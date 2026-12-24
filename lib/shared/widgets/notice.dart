import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'notice.style.g.dart';

/// The amber notice card (§3.10): an icon, then text with a bold key
/// phrase. Marks' inline notice moved here.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.warning = false,
  });

  final InlineSpan text;
  final IconData icon;

  /// A stronger (red-leaning) tone for an actual problem, not just a hint.
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final tone =
        warning
            ? GradeTone(p.behind.withValues(alpha: 0.14), p.behind)
            : p.noticeTone;
    return Container(
      padding: NoticeStyle.padding,
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: BorderRadius.circular(NoticeStyle.radius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: NoticeStyle.iconSize, color: tone.text),
          const SizedBox(width: NoticeStyle.gap),
          Expanded(
            child: Text.rich(
              text,
              style: NoticeStyle.text(
                AppStyle.of(context),
              ).copyWith(height: 1.45, color: tone.text),
            ),
          ),
        ],
      ),
    );
  }
}
