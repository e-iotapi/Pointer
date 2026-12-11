import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// An underlined text action with a 44 px target.
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.onTap});
  final String text;

  /// Null while the action waits (the link stays, not tappable).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      child: Center(
        child: Text(
          text,
          style: AppStyle.of(context).text.caption.copyWith(
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            color: AppPalette.of(context).text,
          ),
        ),
      ),
    ),
  );
}
