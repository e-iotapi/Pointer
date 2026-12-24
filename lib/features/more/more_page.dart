import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/features/more/more_parts.dart';
import 'package:cgpa_calculator/features/more/views/more_view.g.dart';
import 'package:cgpa_calculator/features/more/views/more_view_model.g.dart';
import 'package:flutter/material.dart';

export 'package:cgpa_calculator/features/more/more_parts.dart'
    show moreEntriesOf, moreEyebrow;

/// Board `More`: the bottom bar's fifth item, holding what is not a grade
/// profile (§12). Representatives lives here, not as a destination. The
/// layout is generated (`s_more`); this page only wires it.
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
    final campus = AppSettings.instance.campus?.label;
    return MoreView(
      state: MoreData(
        eyebrow: moreEyebrow(),
        campus: campus ?? '',
        showBack: Navigator.of(context).canPop(),
        showCampus: campus != null,
      ),
      actions: MoreActions(
        onBack: () => Navigator.of(context).maybePop(),
        onOpenRepresentatives: () => openRoute(context, Routes.representatives),
      ),
    );
  }
}
