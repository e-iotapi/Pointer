import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/grading/minor_progress.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/minor.dart';
import 'package:cgpa_calculator/core/storage/stats.dart';
import 'package:cgpa_calculator/features/stats/stats_controller.dart';
import 'package:cgpa_calculator/features/stats/widgets/degree_view.dart';
import 'package:cgpa_calculator/features/stats/widgets/minor_view.dart';
import 'package:cgpa_calculator/features/stats/widgets/progression_view.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The three tabs of Stats.
enum StatsView { progression, degree, minor }

/// Stats: where the CGPA is heading, and how much of the degree is done.
/// Reads the Actual profile only.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key, required this.discipline});

  /// "B3A7", "--A7"…
  final String discipline;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  var _view = StatsView.progression;
  late double? _target = statsTarget;
  late final Map<String, double> _plan = statsPlan;
  late final Set<String> _skipped = statsSkipped;

  StatsData get _data => StatsData.from(
    all: allCourses(),
    discipline: widget.discipline,
    target: _target,
    plan: _plan,
    skipped: _skipped,
    needs: degreeNeeds,
    totalSet: degreeTotalFor(widget.discipline),
  );

  Future<void> _editTotal() async {
    final data = _data;
    final shown = data.audit.totalCredits + data.degreeLeft;
    final controller = TextEditingController(text: shown.round().toString());
    int? read() => int.tryParse(controller.text.trim());
    final result = await showDialog<(int?,)>(
      context: context,
      builder:
          (c) => AppDialog(
            title: 'Credits your degree needs',
            body:
                'Pointer works this out from your courses or your ERP '
                'sheet. If yours is different, set it here.',
            content: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: appFieldStyle(AppPalette.of(c)),
              cursorColor: AppPalette.of(c).text,
              decoration: appFieldDecoration(
                AppPalette.of(c),
                suffix: 'credits',
              ),
              onSubmitted: (_) {
                if ((read() ?? 0) > 0) Navigator.pop(c, (read(),));
              },
            ),
            actions: [
              DialogAction(
                'Save',
                onTap: () {
                  if ((read() ?? 0) > 0) Navigator.pop(c, (read(),));
                },
                ink: true,
              ),
              if (data.totalSet != null)
                DialogAction(
                  'Use Pointer\'s',
                  onTap: () => Navigator.pop(c, (null,)),
                ),
              DialogAction('Cancel', onTap: () => Navigator.pop(c)),
            ],
          ),
    );
    if (result == null || !mounted) return;
    await setDegreeTotal(widget.discipline, result.$1);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Built once per build (docs/topics/05_ui_and_routing.md); refactor P5 memoises it.
    final data = _data;
    return StatsScreen(
      data: data,
      view: _view,
      onViewChanged: (v) => setState(() => _view = v),
      onTargetChanged: (t) {
        setState(() => _target = t);
        setStatsTarget(t);
      },
      // Redraw on every tick; save once, when the slider is let go.
      onPlanChanged: (sem, sgpa) => setState(() => _plan[sem] = sgpa),
      onPlanChangeEnd: (sem, sgpa) {
        _plan[sem] = sgpa;
        setStatsPlan(_plan);
      },
      onIncludeChanged: (sem, on) {
        setState(() => on ? _skipped.remove(sem) : _skipped.add(sem));
        setStatsSkipped(_skipped);
      },
      onBack: () => Navigator.of(context).maybePop(),
      onEditTotal: _editTotal,
      onAssign: (course, tag) async {
        await setCourseCategory(course, tag);
        if (mounted) setState(() {});
      },
      minor: switch (chosenMinor) {
        final m? => minorProgress(m, allCourses(), widget.discipline),
        null => null,
      },
    );
  }
}

/// The presentational half of [StatsPage].
class StatsScreen extends StatelessWidget {
  const StatsScreen({
    super.key,
    required this.data,
    required this.view,
    required this.onViewChanged,
    required this.onTargetChanged,
    required this.onPlanChanged,
    this.onPlanChangeEnd,
    this.onIncludeChanged,
    required this.onBack,
    this.onEditTotal,
    this.onAssign,
    this.minor,
  });

  final StatsData data;
  final StatsView view;
  final ValueChanged<StatsView> onViewChanged;
  final ValueChanged<double> onTargetChanged;
  final void Function(String sem, double sgpa) onPlanChanged;

  /// A plan slider let go: the one time the plan is saved.
  final void Function(String sem, double sgpa)? onPlanChangeEnd;

  /// A future semester ticked into, or out of, the forecast.
  final void Function(String sem, bool included)? onIncludeChanged;
  final VoidCallback onBack;
  final VoidCallback? onEditTotal;
  final AssignCourse? onAssign;

  /// The minor being pursued; its tab shows only then.
  final MinorProgress? minor;

  String get _halves {
    final d = data.discipline;
    final parts = [d.substring(0, 2), d.substring(2, 4)]
      ..removeWhere((h) => h == '--');
    return parts.length == 2
        ? '${parts.join(' ')} · dual degree'
        : parts.join();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final pr = minor;
    // The U group has no Progression yet: Degree, saying it is coming, is
    // all they see. Without a minor, its tab falls back to the degree.
    final u = AppSettings.instance.batch >= firstUBatch;
    final shown =
        u || (view == StatsView.minor && pr == null) ? StatsView.degree : view;
    final degree = shown == StatsView.degree;
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.lg,
                    Space.gutter,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              switch (shown) {
                                StatsView.progression => 'Progression',
                                StatsView.degree => _halves,
                                StatsView.minor => 'Minor in ${pr!.minor.name}',
                              },
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TypeScale.caption.copyWith(
                                fontSize: 12.5,
                                color: p.textMuted,
                              ),
                            ),
                            Text(
                              switch (shown) {
                                StatsView.progression => 'Where you land',
                                StatsView.degree => 'Degree progress',
                                StatsView.minor => 'Minor requirements',
                              },
                              // Two lines at large text rather than a cut
                              // (T9.1).
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TypeScale.title.copyWith(color: p.text),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      CircleIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        onPressed: onBack,
                        size: 44,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (!u)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Row(
                    children: [
                      for (final v in StatsView.values)
                        if (v != StatsView.minor || pr != null) ...[
                          if (v != StatsView.values.first)
                            const SizedBox(width: 7),
                          Expanded(
                            child: KeyedSubtree(
                              key:
                                  v == StatsView.degree
                                      ? tourKey('stats.degree')
                                      : null,
                              child: PillButton(
                                label: switch (v) {
                                  // Short enough for three tabs at 320 × 1.5.
                                  StatsView.progression => 'Progress',
                                  StatsView.degree => 'Degree',
                                  StatsView.minor => 'Minor',
                                },
                                selected: shown == v,
                                onPressed: () => onViewChanged(v),
                                height: 38,
                                expand: true,
                              ),
                            ),
                          ),
                        ],
                    ],
                  ),
                ),
                if (!u) const SizedBox(height: 14),
                Expanded(
                  child:
                      shown == StatsView.minor
                          ? MinorView(progress: pr!)
                          : u
                          ? const _DegreeComingSoon()
                          : degree
                          ? DegreeView(
                            data: data,
                            onEditTotal: onEditTotal,
                            onAssign: onAssign,
                          )
                          : ProgressionView(
                            data: data,
                            onTargetChanged: onTargetChanged,
                            onPlanChanged: onPlanChanged,
                            onPlanChangeEnd: onPlanChangeEnd,
                            onIncludeChanged: onIncludeChanged,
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

/// Dark bar pinned to the bottom of both views.
class StatsFooter extends StatelessWidget {
  const StatsFooter({
    super.key,
    required this.label,
    required this.value,
    required this.trailing,
    this.emphasis = false,
  });

  final String label;
  final String value;
  final Widget trailing;

  /// The value is the headline (board `Stats`: "8.10 CGPA", large, mint);
  /// otherwise it is a line of detail and [trailing] is the number.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      decoration: BoxDecoration(
        color: p.navBackground,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.label.copyWith(
                    fontSize: 9.5,
                    color: p.navIcon,
                  ),
                ),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      emphasis
                          ? TypeScale.title.copyWith(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: p.hero,
                          )
                          : TypeScale.body.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.isDark ? p.text : p.onInverse,
                          ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          trailing,
        ],
      ),
    );
  }
}

/// Scrolls [children] with room under them for a pinned [footer]. When
/// [pinned] is given and the body is tall enough, it stays above the scroll.
class StatsBody extends StatelessWidget {
  const StatsBody({
    super.key,
    required this.children,
    required this.footer,
    this.pinned,
  });

  static const _pinMinHeight = 560.0;

  final List<Widget> children;
  final Widget footer;

  /// Built with whether it is pinned; unpinned it leads the scrolling list.
  final Widget Function(bool pinned)? pinned;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, c) {
        final pin =
            pinned != null && c.maxHeight >= _pinMinHeight && scale <= 1.3;
        final top = pinned?.call(pin);
        return Column(
          children: [
            if (pin)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.sm,
                ),
                child: top!,
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  if (!pin && top != null) ...[top, const SizedBox(height: 14)],
                  ...children,
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                0,
                Space.gutter,
                Space.lg + bottom,
              ),
              child: footer,
            ),
          ],
        );
      },
    );
  }
}

/// The U group follows a new degree policy the Senate has not published;
/// until it does, their Degree view says so instead of measuring them
/// against the old one.
class _DegreeComingSoon extends StatelessWidget {
  const _DegreeComingSoon();

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.topCenter,
    child: Padding(
      // The gutter DegreeView keeps.
      padding: EdgeInsets.all(Space.gutter),
      child: Notice(
        icon: Icons.school_outlined,
        text: TextSpan(
          text:
              'Your Degree Requirements are coming soon. They will be out as '
              'soon as the Senate explains the new Degree policy.',
        ),
      ),
    ),
  );
}
