import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'count_pill.style.g.dart';

/// Board 3.6: the selected count pill is mint.
class CountPill extends StatelessWidget {
  const CountPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: CountPillStyle.fill(p, selected),
        shape: StadiumBorder(
          side: BorderSide(color: CountPillStyle.stroke(p, selected)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: CountPillStyle.height,
            padding: CountPillStyle.padding,
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: CountPillStyle.label(
                  AppStyle.of(context),
                ).copyWith(color: CountPillStyle.ink(p, selected)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
