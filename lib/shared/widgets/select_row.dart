import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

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
      color: fill ?? p.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.outline),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: AppStyle.of(context).text.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: placeholder ? p.textMuted : p.text,
                    ),
                  ),
                ),
                if (onTap != null)
                  Icon(Icons.expand_more_rounded, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
