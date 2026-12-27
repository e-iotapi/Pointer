import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'amber_pill.style.g.dart';

/// An outlined amber pill, 34 tall: the quiet answer to a report.
class AmberPill extends StatelessWidget {
  const AmberPill(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = AmberPillStyle.ink(AppPalette.of(context));
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: ink, width: AmberPillStyle.strokeWidth),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: AmberPillStyle.height,
          padding: AmberPillStyle.padding,
          alignment: Alignment.center,
          child: Text(
            label,
            style: AmberPillStyle.label(
              AppStyle.of(context),
            ).copyWith(color: ink),
          ),
        ),
      ),
    );
  }
}
