import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';

part 'row_group.style.g.dart';

/// A card of rows with hairlines between them.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0)
              Divider(
                height: RowGroupStyle.dividerHeight,
                indent: RowGroupStyle.dividerInset,
                endIndent: RowGroupStyle.dividerInset,
                color: RowGroupStyle.dividerColor(p),
              ),
            c,
          ],
        ],
      ),
    );
  }
}
