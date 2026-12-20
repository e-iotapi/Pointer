/// The four admin-only pieces: scope pills, campus pills, a name with its
/// short email, and the manager home header. Generic widgets live in
/// `lib/shared/widgets`.
library;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/shared/short_email.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:go_router/go_router.dart';

/// Every maintainer screen wears its scope in the header (§13): a campus
/// pill and a department or course pill.
class ScopePills extends StatelessWidget {
  const ScopePills({super.key, required this.campus, this.scope});
  final String campus;
  final String? scope;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      ScopeChip(campusName(campus), icon: Icons.place_outlined),
      if (scope != null) ScopeChip(scope!, muted: true),
    ],
  );
}

/// The four campuses as equal pills (the board's short "Hyd"), as the Open as
/// pickers draw them.
class CampusPills extends StatelessWidget {
  const CampusPills({super.key, required this.campus, required this.onSelected});
  final String campus;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => ChoicePills<String>(
    values: [for (final c in Campus.values) c.name],
    selected: campus,
    label: (c) => c == 'hyderabad' ? 'Hyd' : campusName(c),
    equal: true,
    onSelected: onSelected,
  );
}

/// "f20230456@goa" — the part before the domain, for the Audit log.
/// A name, then its email in the short campus form (`f20190001@goa`); the
/// name keeps up to 60% of the row (N5).
class NameEmail extends StatelessWidget {
  const NameEmail(this.name, this.email, {super.key});
  final String name;
  final String email;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return LayoutBuilder(
      builder:
          (context, c) => Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: c.maxWidth * 0.6),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  shortEmail(email),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: TypeScale.caption.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          ),
    );
  }
}

/// The header of a manager home (Controls, Your department; §10.1 item 3):
/// eyebrow and a 27/800 title, with Back to Pointer on the right.
class ManagerHomeHeader extends StatelessWidget {
  const ManagerHomeHeader({
    super.key,
    required this.eyebrow,
    required this.title,
  });
  final String eyebrow, title;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final eyebrowText = Text(
      eyebrow,
      style: TypeScale.label.copyWith(color: p.textMuted),
    );
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TypeScale.title.copyWith(
        fontSize: 27,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
    );
    final back = PillButton(
      label: 'Back to Pointer',
      icon: Icons.arrow_back_rounded,
      padding: 12,
      onPressed: () {
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.pop();
        } else {
          GoRouter.maybeOf(context)?.go('/');
        }
      },
    );
    // Large text: the button gets a line of its own, so the eyebrow and the
    // title keep the full width.
    if (MediaQuery.textScalerOf(context).scale(10) > 12) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(alignment: Alignment.centerRight, child: back),
          const SizedBox(height: 6),
          eyebrowText,
          const SizedBox(height: 2),
          titleText,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [eyebrowText, const SizedBox(height: 2), titleText],
          ),
        ),
        const SizedBox(width: Space.sm),
        back,
      ],
    );
  }
}
