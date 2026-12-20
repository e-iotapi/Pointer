import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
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
/// (this page must not import the registry: registry -> features ->
/// more_module -> this page would be an import cycle).
List<MoreEntry> Function() moreEntriesOf = () => const [];

/// Board `More`: the bottom bar's fifth item, holding what is not a grade
/// profile (§12). Representatives lives here, not as a destination.
class MorePage extends StatefulWidget {
  const MorePage({super.key});

  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> {
  @override
  void initState() {
    super.initState();
    refreshContribState();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final campus = AppSettings.instance.campus?.label;
    return PageFrame(
      header: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  moreEyebrow(),
                  style: TypeScale.label.copyWith(color: p.textMuted),
                ),
                const SizedBox(height: 3),
                Semantics(
                  header: true,
                  child: Text(
                    'More',
                    style: TypeScale.title.copyWith(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (Navigator.of(context).canPop())
            CircleIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              size: 44,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
        ],
      ),
      children: [
        KeyedSubtree(
          key: tourKey('more.reps'),
          child: MoreCard(
            icon: Icons.groups_outlined,
            title: 'Representatives',
            subtitle: 'Your department president and the CR for each course',
            onTap: () => openRoute(context, Routes.representatives),
          ),
        ),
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
        if (campus != null) ...[
          const SizedBox(height: 13),
          Text.rich(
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
            style: TypeScale.caption.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: p.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// A listenable that never fires, for entries that are always shown.
class _Never implements Listenable {
  const _Never();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
