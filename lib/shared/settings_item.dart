import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// The rows of the Settings screen, here so a feature's SettingsEntry
/// (app/module.dart) can draw one without importing the Settings feature.

/// A settings row: label, value or subtitle, chevron.
class SettingsItem extends StatelessWidget {
  const SettingsItem({
    super.key,
    required this.label,
    this.onTap,
    this.value,
    this.valueTooltip,
    this.strong = false,
    this.icon,
    this.swatch,
    this.chevron = true,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final String? value;

  /// The full text, when [value] is shortened (e.g. the discipline code).
  final String? valueTooltip;

  /// Accent the value, for the settings that define the degree.
  final bool strong;
  final IconData? icon;
  final Color? swatch;
  final bool chevron;

  /// Null for a read-only row: not tappable, and no chevron.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.minTouch),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: p.text),
              const SizedBox(width: 11),
            ],
            if (swatch != null) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: swatch,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: SettingsSubtitled(
                subtitle,
                SettingsLabelValue(
                  label: label,
                  value: value,
                  valueTooltip: valueTooltip,
                  strong: strong,
                ),
              ),
            ),
            if (chevron && onTap != null) ...[
              const SizedBox(width: Space.xs),
              Icon(Icons.chevron_right_rounded, size: 18, color: p.textMuted),
            ],
          ],
        ),
      ),
    );
    return onTap == null
        ? MergeSemantics(child: row)
        : InkWell(onTap: onTap, child: row);
  }
}

/// A row with a switch; the whole row toggles it.
class SettingsSwitchItem extends StatelessWidget {
  const SettingsSwitchItem({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Sizes.minTouch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: p.text),
                  const SizedBox(width: 11),
                ],
                Expanded(
                  child: SettingsSubtitled(
                    subtitle,
                    Text(
                      label,
                      style: TypeScale.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                  ),
                ),
                Switch(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] with a muted line under it, when there is one (Settings board).
class SettingsSubtitled extends StatelessWidget {
  const SettingsSubtitled(this.subtitle, this.child, {super.key});
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = subtitle;
    if (s == null) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: 2),
        Text(
          s,
          style: TypeScale.caption.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: AppPalette.of(context).textMuted,
          ),
        ),
      ],
    );
  }
}

/// A settings label and its value on one line. The label keeps its natural
/// width (up to 60% of the row) so a word like "Discipline" never breaks
/// mid-word; the value takes the rest, right-aligned, and ellipsizes.
class SettingsLabelValue extends StatelessWidget {
  const SettingsLabelValue({
    super.key,
    required this.label,
    this.value,
    this.valueTooltip,
    this.strong = false,
  });

  final String label;
  final String? value;

  /// The full text, when [value] is shortened (e.g. the discipline code).
  final String? valueTooltip;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final labelStyle = TypeScale.body.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: p.text,
    );
    final v = value;
    if (v == null) return Text(label, style: labelStyle);
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          // Merged as Text merges it, or the measure misses the theme's
          // letter spacing.
          text: TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(labelStyle),
          ),
          maxLines: 1,
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout();
        final natural = painter.width + 1;
        painter.dispose();
        return Row(
          children: [
            SizedBox(
              width: natural.clamp(0, c.maxWidth * 0.6).toDouble(),
              child: Text(label, style: labelStyle),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Builder(
                builder: (context) {
                  final text = Text(
                    v,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    semanticsLabel: valueTooltip ?? v,
                    style: TypeScale.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                      color: strong ? p.accent : p.textMuted,
                    ),
                  );
                  return valueTooltip == null
                      ? text
                      : Tooltip(message: valueTooltip, child: text);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
