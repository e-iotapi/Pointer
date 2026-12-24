import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'select_row.style.g.dart';

/// A 44-tall select: the choice and a chevron, opening a sheet (not a
/// Material dropdown).
class SelectRow extends StatelessWidget {
  const SelectRow({
    super.key,
    required this.text,
    required this.onTap,
    this.placeholder = false,
    this.fill,
  });
  final String text;

  /// Null makes the row plain: no chevron, no ink (a single choice).
  final VoidCallback? onTap;
  final bool placeholder;

  /// Overrides the box colour (default: the page background).
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Material(
      color: fill ?? SelectRowStyle.fill(p),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SelectRowStyle.radius),
        side: BorderSide(color: SelectRowStyle.stroke(p)),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SelectRowStyle.radius),
        ),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: SelectRowStyle.minHeight,
          ),
          child: Padding(
            padding: SelectRowStyle.padding,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: SelectRowStyle.label(
                      AppStyle.of(context),
                    ).copyWith(color: SelectRowStyle.ink(p, placeholder)),
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.expand_more_rounded,
                    color: SelectRowStyle.chevronInk(p),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
