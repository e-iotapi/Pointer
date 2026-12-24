import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'sliver_row_group.style.g.dart';

/// A long card of rows that builds only the rows on screen (docs/topics/05_ui_and_routing.md):
/// the same rounded `surface` card and inset hairlines as `RowGroup`, as a
/// sliver. `PageFrame` places it among its children as it is; elsewhere put
/// it in a `CustomScrollView`. Keep `RowGroup` for groups under about 12
/// rows.
class SliverRowGroup extends StatelessWidget {
  const SliverRowGroup({
    super.key,
    required this.count,
    required this.row,
    this.inset = SliverRowGroupStyle.inset,
    this.radius,
  });

  final int count;
  final IndexedWidgetBuilder row;

  /// How far the hairlines stop short of each edge.
  final double inset;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final corner = Radius.circular(
      radius ?? SliverRowGroupStyle.radius(AppStyle.of(context)),
    );
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: SliverRowGroupStyle.fill(p),
        borderRadius: BorderRadius.all(corner),
      ),
      sliver: SliverList.separated(
        itemCount: count,
        separatorBuilder:
            (_, _) => Divider(
              height: SliverRowGroupStyle.dividerHeight,
              indent: inset,
              endIndent: inset,
              color: SliverRowGroupStyle.dividerColor(p),
            ),
        // Each row hosts its own ink over the card's fill; the end rows
        // clip it to the card's corners.
        itemBuilder:
            (context, i) => Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? corner : Radius.zero,
                bottom: i == count - 1 ? corner : Radius.zero,
              ),
              clipBehavior:
                  i == 0 || i == count - 1 ? Clip.antiAlias : Clip.none,
              child: row(context, i),
            ),
      ),
    );
  }
}
