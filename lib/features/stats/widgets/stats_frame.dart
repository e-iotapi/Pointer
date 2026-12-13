import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// Dark bar pinned to the bottom of both views.
class StatsFooter extends StatelessWidget {
  const StatsFooter({
    super.key,
    required this.label,
    required this.value,
    required this.trailing,
    this.emphasis = false,
  });

  final String label;
  final String value;
  final Widget trailing;

  /// The value is the headline (board `Stats`: "8.10 CGPA", large, mint);
  /// otherwise it is a line of detail and [trailing] is the number.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      decoration: BoxDecoration(
        color: p.navBackground,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.label.copyWith(
                    fontSize: 9.5,
                    color: p.navIcon,
                  ),
                ),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      emphasis
                          ? TypeScale.title.copyWith(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: p.hero,
                          )
                          : TypeScale.body.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.isDark ? p.text : p.onInverse,
                          ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          trailing,
        ],
      ),
    );
  }
}

/// Scrolls [children] with room under them for a pinned [footer]. When
/// [pinned] is given and the body is tall enough, it stays above the scroll.
class StatsBody extends StatelessWidget {
  const StatsBody({
    super.key,
    required this.children,
    required this.footer,
    this.pinned,
  });

  static const _pinMinHeight = 560.0;

  final List<Widget> children;
  final Widget footer;

  /// Built with whether it is pinned; unpinned it leads the scrolling list.
  final Widget Function(bool pinned)? pinned;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, c) {
        final pin =
            pinned != null && c.maxHeight >= _pinMinHeight && scale <= 1.3;
        final top = pinned?.call(pin);
        return Column(
          children: [
            if (pin)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.sm,
                ),
                child: top!,
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  if (!pin && top != null) ...[top, const SizedBox(height: 14)],
                  ...children,
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                0,
                Space.gutter,
                Space.lg + bottom,
              ),
              child: footer,
            ),
          ],
        );
      },
    );
  }
}
