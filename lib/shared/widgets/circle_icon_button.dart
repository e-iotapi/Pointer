import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// Round header action (analytics, settings…). [tooltip] doubles as the
/// screen-reader label.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = Sizes.iconButton,
    this.filled = false,
  });

  /// Accent fill with a background-coloured icon (readable in light and dark), for the one primary action.
  final bool filled;

  final double size;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    // Tooltip normally adds its own semantics label; that stacks with the
    // InkWell's button node and screen readers announce the label twice
    // ("Close Close"). excludeFromSemantics + one explicit Semantics node
    // keeps a single, correctly labelled node (BUG-29).
    return Semantics(
      container: true, // its own node, never merged into a header's title
      button: true,
      label: tooltip,
      enabled: onPressed != null,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: filled ? p.accent : p.surface,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: Icon(
                icon,
                size: 20,
                color: filled ? p.background : p.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
