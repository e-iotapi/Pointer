import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:flutter/material.dart';

/// "GOA · B3 A7 · 2026-27 SEM 1": campus, degrees and the running term.
String moreEyebrow({DateTime? now}) =>
    [
      if (AppSettings.instance.campus case final c?) c.label,
      [
        AppSettings.instance.discipline.substring(0, 2),
        AppSettings.instance.discipline.substring(2),
      ].where((h) => h != '--' && h != 'B-').join(' '),
      termLabel(currentTerm(now ?? DateTime.now())),
    ].where((s) => s.isNotEmpty).join(' · ').toUpperCase();

/// Where the page gets its cards; `registerModules` sets it to `moreEntries`
/// (this file must not import the registry: registry -> features ->
/// more_module -> more page would be an import cycle).
List<MoreEntry> Function() moreEntriesOf = () => const [];

/// Code-owned in `s_more`: the Representatives card with its tour key.
class MoreRepresentativesCard extends StatelessWidget {
  const MoreRepresentativesCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: tourKey('more.reps'),
    child: MoreCard(
      icon: Icons.groups_outlined,
      title: 'Representatives',
      subtitle: 'Your department president and the CR for each course',
      onTap: onTap,
    ),
  );
}

/// Code-owned in `s_more`: the other modules' cards, each shown while its
/// entry is visible. They are builders, so Figma cannot draw them.
class MoreEntryCards extends StatelessWidget {
  const MoreEntryCards({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final e in moreEntriesOf())
        ListenableBuilder(
          listenable: e.rebuildOn ?? const _Never(),
          builder: (context, _) {
            if (!e.visible()) return const SizedBox.shrink();
            final card = e.builder(context);
            return Padding(
              padding: const EdgeInsets.only(top: 9),
              child:
                  e.tourId == null
                      ? card
                      : KeyedSubtree(key: tourKey(e.tourId!), child: card),
            );
          },
        ),
    ],
  );
}

/// Code-owned in `s_more`: "Everything here is for (campus) only", with the
/// campus in bold (rich text, which the generator does not draw).
class MoreCampusNote extends StatelessWidget {
  const MoreCampusNote({super.key, required this.campus});
  final String campus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 13),
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Everything here is for '),
          TextSpan(
            text: campus,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const TextSpan(
            text:
                ' only. Reviews, resources and representatives differ '
                'per campus because the teaching does.',
          ),
        ],
      ),
      style: AppStyle.of(
        context,
      ).text.caption.copyWith(color: AppPalette.of(context).textMuted),
    ),
  );
}

/// A listenable that never fires, for entries that are always shown.
class _Never implements Listenable {
  const _Never();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
