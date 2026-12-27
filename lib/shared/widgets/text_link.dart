import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'text_link.style.g.dart';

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
      constraints: const BoxConstraints(
        minWidth: TextLinkStyle.minSize,
        minHeight: TextLinkStyle.minSize,
      ),
      child: Center(
        child: Text(
          text,
          style: TextLinkStyle.label(AppStyle.of(context)).copyWith(
            decoration: TextDecoration.underline,
            color: TextLinkStyle.ink(AppPalette.of(context)),
          ),
        ),
      ),
    ),
  );
}
