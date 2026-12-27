import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'stars.style.g.dart';

/// Five stars, tappable when [onChanged] is set.
class Stars extends StatelessWidget {
  const Stars({
    super.key,
    required this.value,
    this.onChanged,
    this.size = StarsStyle.size,
  });
  final int value;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Semantics(
      label: '$value of 5 stars',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            GestureDetector(
              onTap: onChanged == null ? null : () => onChanged!(i),
              child: Padding(
                padding: EdgeInsets.all(
                  onChanged == null ? 0 : StarsStyle.tapPadding,
                ),
                child: Icon(
                  i <= value ? Icons.star_rounded : Icons.star_border_rounded,
                  size: size,
                  color: StarsStyle.ink(p, i <= value),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
