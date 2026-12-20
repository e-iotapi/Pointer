import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// A row of choices, one selected, flexing to the width.
class ChoicePills<T> extends StatelessWidget {
  const ChoicePills({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.equal = false,
    this.count,
    this.small = false,
  });

  /// The 32 high, 11.5 pt pills of the Your links board.
  final bool small;

  final List<T> values;
  final T? selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  /// Equal-width children in a `Row`, for tab rows. A hugging `Wrap`
  /// otherwise.
  final bool equal;

  /// An optional trailing count, shown after the label as " 214".
  final String Function(T)? count;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(T v) {
      final on = v == selected;
      final n = count?.call(v);
      final text = Text(
        n == null ? label(v) : '${label(v)} $n',
        maxLines: equal ? 1 : null,
        style: AppStyle.of(context).text.body.copyWith(
          fontSize: small ? 11.5 : 12.5,
          fontWeight: on ? FontWeight.w700 : FontWeight.w600,
          color: on ? p.onInverse : p.text,
        ),
      );
      return Semantics(
        selected: on,
        button: true,
        label: n == null ? label(v) : '${label(v)} $n',
        // One node: the label replaces the text inside, and so the tap moves up.
        excludeSemantics: true,
        onTap: () => onSelected(v),
        child: Material(
          color: on ? p.inverse : Colors.transparent,
          shape: StadiumBorder(
            side:
                on
                    ? BorderSide.none
                    : BorderSide(color: small ? p.outline : p.border),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => onSelected(v),
            child: Container(
              // A long label wraps and the pill grows; it never clips.
              constraints: BoxConstraints(
                minWidth: 44,
                minHeight: small ? 32 : Sizes.pill,
              ),
              // Equal tabs share the width, so they keep only a little
              // padding of their own (§10.1 item 2).
              padding: EdgeInsets.symmetric(
                horizontal: equal ? 4 : (small ? 12 : 14),
                vertical: equal ? 0 : 5,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                // An equal tab shrinks its label rather than break a word.
                child:
                    equal
                        ? FittedBox(fit: BoxFit.scaleDown, child: text)
                        : text,
              ),
            ),
          ),
        ),
      );
    }

    if (equal) {
      return Row(
        children: [
          for (final (i, v) in values.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(child: pill(v)),
          ],
        ],
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final v in values) pill(v)],
    );
  }
}
