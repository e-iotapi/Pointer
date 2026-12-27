import 'package:cgpa_calculator/core/catalog/add_course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:flutter/material.dart';

part 'category_dropdown.style.g.dart';

/// "Counts as": a sheet of the discipline's categories plus [value], the
/// current one ticked.
Future<String?> pickCategory(
  BuildContext context, {
  required String value,
  required String discipline,
}) async {
  final p = AppPalette.of(context);
  final options = {...categoryOptions(discipline), value};
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: CategoryDropdownStyle.fill(p),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(CategoryDropdownStyle.sheetRadius),
      ),
    ),
    constraints: const BoxConstraints(
      maxWidth: CategoryDropdownStyle.sheetMaxWidth,
    ),
    builder:
        (c) => SafeArea(
          child: SingleChildScrollView(
            padding: CategoryDropdownStyle.sheetPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: CategoryDropdownStyle.headingPadding,
                  child: Text(
                    'COUNTS AS',
                    style: CategoryDropdownStyle.heading(
                      AppStyle.of(context),
                    ).copyWith(color: CategoryDropdownStyle.headingInk(p)),
                  ),
                ),
                for (final t in options)
                  CardRow(
                    title: categoryLabel(t, discipline),
                    minHeight: CategoryDropdownStyle.rowHeight,
                    trailing:
                        t == value
                            ? Icon(
                              Icons.check_rounded,
                              color: CategoryDropdownStyle.ink(p),
                            )
                            : const SizedBox.shrink(),
                    onTap: () => Navigator.pop(c, t),
                  ),
              ],
            ),
          ),
        ),
  );
  return picked;
}

/// The "counts as" menu: the discipline's categories plus [value].
class CategoryDropdown extends StatelessWidget {
  const CategoryDropdown({
    super.key,
    required this.value,
    required this.discipline,
    required this.onChanged,
    this.bordered = true,
  });

  final String value;
  final String discipline;
  final ValueChanged<String> onChanged;

  /// Off on a coloured card, where the white field needs no outline.
  final bool bordered;

  Future<void> _open(BuildContext context) async {
    final picked = await pickCategory(
      context,
      value: value,
      discipline: discipline,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final label = categoryLabel(value, discipline);
    return Semantics(
      button: true,
      label: 'Counts as $label',
      excludeSemantics: true,
      child: Material(
        color: CategoryDropdownStyle.fill(p),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(CategoryDropdownStyle.radius),
          side:
              bordered
                  ? BorderSide(color: CategoryDropdownStyle.stroke(p))
                  : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: SizedBox(
            height: CategoryDropdownStyle.height,
            child: Padding(
              padding: CategoryDropdownStyle.padding,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CategoryDropdownStyle.label(
                        AppStyle.of(context),
                      ).copyWith(color: CategoryDropdownStyle.ink(p)),
                    ),
                  ),
                  const SizedBox(width: CategoryDropdownStyle.gap),
                  Icon(
                    Icons.expand_more_rounded,
                    size: CategoryDropdownStyle.iconSize,
                    color: CategoryDropdownStyle.iconInk(p),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
