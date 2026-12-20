import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:flutter/material.dart';

const _campuses = ['goa', 'hyderabad', 'pilani'];

/// A pushed list of campuses; copy of the programme picker. Saves the pick
/// on this device and pops with it.
class CampusPickPage extends StatelessWidget {
  const CampusPickPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final selected = viewCampus();
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xxl,
                Space.gutter,
                Space.xxl,
              ),
              children: [
                Row(
                  children: [
                    CircleIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      size: 44,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OWNERS AND ADMINS · VIEW ONLY',
                            style: TypeScale.label.copyWith(color: p.textMuted),
                          ),
                          Semantics(
                            header: true,
                            child: Text(
                              'Pick a campus',
                              style: TypeScale.title.copyWith(
                                fontSize: 19,
                                color: p.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Material(
                    color: p.surface,
                    child: Column(
                      children: [
                        for (final (i, c) in _campuses.indexed) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 13,
                              endIndent: 13,
                              color: p.divider,
                            ),
                          CardRow(
                            title: campusName(c),
                            trailing:
                                c == selected
                                    ? Icon(Icons.check_rounded, color: p.text)
                                    : const SizedBox.shrink(),
                            onTap: () async {
                              await setViewCampus(c);
                              if (context.mounted) Navigator.pop(context, c);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.md),
                Text(
                  'Changes what Representatives, Course reviews and Resources '
                  'show on this device. Nothing is saved to your account.',
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    height: 1.45,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
