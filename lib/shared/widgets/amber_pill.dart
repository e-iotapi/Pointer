import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// An outlined amber pill, 34 tall: the quiet answer to a report.
class AmberPill extends StatelessWidget {
  const AmberPill(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppPalette.of(context).noticeTone;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: t.text, width: 1.2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppStyle.of(context).text.body.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: t.text,
            ),
          ),
        ),
      ),
    );
  }
}
