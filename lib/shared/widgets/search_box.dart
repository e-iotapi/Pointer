import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'search_box.style.g.dart';

/// A search field, 46 tall, radius 23 (§3.20).
class SearchBox extends StatelessWidget {
  const SearchBox({
    super.key,
    required this.controller,
    required this.hint,
    this.trailing,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    // Its own semantics node: results drawn under the box (the course
    // pickers) would otherwise regroup the field's semantics, and on the
    // web that swaps in a fresh, empty input, wiping what was typed.
    return Semantics(
      container: true,
      child: Container(
        height: SearchBoxStyle.height,
        padding: SearchBoxStyle.padding,
        decoration: BoxDecoration(
          color: SearchBoxStyle.fill(p),
          borderRadius: BorderRadius.circular(SearchBoxStyle.radius),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              size: SearchBoxStyle.iconSize,
              color: SearchBoxStyle.hintInk(p),
            ),
            const SizedBox(width: SearchBoxStyle.gap),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                style: SearchBoxStyle.input(
                  AppStyle.of(context),
                ).copyWith(color: SearchBoxStyle.ink(p)),
                cursorColor: SearchBoxStyle.ink(p),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: SearchBoxStyle.hint(
                    AppStyle.of(context),
                  ).copyWith(color: SearchBoxStyle.hintInk(p)),
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: SearchBoxStyle.gap),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
