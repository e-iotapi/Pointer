import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// The "Are you the department president?" block: the owners' public contact,
/// nothing while it is switched off. Shared by every empty state that points
/// students at the people who can fix it.
Widget publicContactBlock(BuildContext context) {
  final p = AppPalette.of(context);
  final caption = TypeScale.caption.copyWith(height: 1.45, color: p.textMuted);
  return FutureBuilder<PublicContact?>(
    future: roleStore?.publicContact().catchError((_) => null),
    builder: (context, s) {
      final c = s.data;
      if (c == null || !c.enabled || c.target.isEmpty) {
        return const SizedBox.shrink();
      }
      final uri = switch (c.method) {
        'phone' => Uri.parse('tel:${c.target}'),
        'email' => Uri.parse('mailto:${c.target}'),
        _ => Uri.parse(
          'https://wa.me/${c.target.replaceAll(RegExp(r'[^0-9]'), '')}',
        ),
      };
      final tone = p.noticeTone;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
              decoration: BoxDecoration(
                color: tone.fill,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ARE YOU THE DEPARTMENT PRESIDENT?',
                    style: TypeScale.label.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: tone.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'You can post resources for your whole department '
                    'once you have access. Get in touch and it takes a '
                    'minute to set up.',
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      height: 1.45,
                      color: tone.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ContactRow(
                    name: c.name,
                    how: switch (c.method) {
                      'phone' => 'By phone',
                      'email' => 'By email',
                      _ => 'On WhatsApp',
                    },
                    onTap: () => openUrl('$uri'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This block shows only while the owners keep a public '
              'contact switched on.',
              style: caption,
            ),
          ],
        ),
      );
    },
  );
}

/// The ink row in the public contact block: a mint disc, then "Message"
/// and the name over how. The number itself is never drawn.
class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.name,
    required this.how,
    required this.onTap,
  });
  final String name, how;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Material(
      color: p.inverse,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: p.hero,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 14,
                    color: p.onHero,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Message $name',
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.onInverse,
                        ),
                      ),
                      Text(
                        how,
                        style: TypeScale.caption.copyWith(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                          color: p.onInverse.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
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
