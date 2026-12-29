part of 'add_course_sheet.dart';

/// Search, manual entry and adding; the layout is in [_AddCourseSheetState].
abstract class _AddCourseState extends State<AddCourseSheet> {
  final _query = TextEditingController();
  List<CourseHit> _hits = const [];
  CourseHit? _picked;
  String _category = noCategory;
  int _grade = GradeCode.clr;

  // Manual entry, for courses not in the BITS list.
  bool _manual = false;
  final _dept = TextEditingController();
  final _number = TextEditingController();
  final _title = TextEditingController();
  double _credits = 3;
  String? _manualCategory;
  int _manualGrade = GradeCode.clr;

  /// Hits follow the search after a pause in typing (docs/topics/05_ui_and_routing.md).
  final _typed = Debouncer();

  /// Every course's rating on my campus: the saved copy at once, the fresh
  /// one when it lands. Null = none yet; never a spinner.
  Map<String, ReviewStats>? _ratings;
  bool _ratingsFailed = false;

  @override
  void initState() {
    super.initState();
    final store = reviewStore, campus = myCampus;
    if (store == null || campus == null) return;
    _ratings = store.peekIndex(campus);
    store
        .index(campus)
        .then(
          (m) {
            if (mounted) setState(() => _ratings = m);
          },
          onError: (_) {
            // A saved copy stays; with none, rows go without stars.
            if (mounted && _ratings == null) {
              setState(() => _ratingsFailed = true);
            }
          },
        );
  }

  @override
  void dispose() {
    _learner.dispose();
    _typed.dispose();
    for (final c in [_query, _dept, _number, _title]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _manualId => manualCourseId(_dept.text, _number.text);

  bool _same(Course c, String id) =>
      sameCourseId(c.id, id) || courseGraph.same(c.id, id);

  /// The course is already in this semester: it cannot be added twice.
  bool _heldHere(String id) =>
      widget.held.any((c) => c.sem == widget.sem && _same(c, id));

  String? get _manualHeldIn => _heldHere(_manualId) ? widget.sem : null;

  Course? get _manualCourse {
    if (_dept.text.trim().isEmpty ||
        _number.text.trim().isEmpty ||
        _title.text.trim().isEmpty ||
        _manualHeldIn != null) {
      return null;
    }
    final category =
        _manualCategory ?? categoryFor(_manualId, widget.discipline);
    return newCourse(
      CourseHit(
        id: _manualId,
        title: _title.text.trim(),
        credits: _credits,
        category: category,
      ),
      sem: widget.sem,
      discipline: widget.discipline,
      category: category,
      profile: widget.profile,
      grade: _manualGrade,
    );
  }

  // The debounced search (docs/topics/05_ui_and_routing.md) means the box can outrun _hits while
  // typing; track which query _hits answers so a still-pending search can't
  // leave the previous query's rows on screen and tappable (BUG-17).
  String _hitsQuery = '';

  final _learner = QueryLearner();

  void _search(String q) => setState(() {
    _hitsQuery = q;
    _hits = searchCourses(
      q,
      held: widget.held,
      discipline: widget.discipline,
      master: widget.master,
      learner: _learner,
    );
    if (_picked != null && !_hits.any((h) => h.id == _picked!.id)) {
      _picked = null;
    }
  });

  List<CourseHit> get _currentHits =>
      _hitsQuery == _query.text ? _hits : const [];

  void _pick(CourseHit h) => setState(() {
    _learner.picked(h.id);
    _picked = h;
    _category = h.category;
    _grade = GradeCode.clr;
  });

  Course? get _course =>
      _picked == null
          ? null
          : newCourse(
            _picked!,
            sem: widget.sem,
            discipline: widget.discipline,
            category: _category,
            profile: widget.profile,
            grade: _grade,
          );

  /// Adds [course], after an override when it takes the semester past
  /// [maxSemesterCredits]. The U group has no cap: their load is counted in
  /// credit hours, and no limit for those is published yet.
  Future<void> _add(BuildContext context, Course course) async {
    final others = [
      for (final c in widget.held)
        if (c.sem != widget.sem && _same(c, course.id)) c,
    ];
    if (others.isNotEmpty) {
      final where = [
        for (final c in others)
          '${semLabel(c.sem)}${heldGradeNote(c, widget.profile)}',
      ].join(' and ');
      final marks =
          hasMarksFor([course.id, for (final c in others) c.id])
              ? ' Its marks will be cleared too.'
              : '';
      final go = await confirmDialog(
        context,
        title: 'Replace the earlier ${course.id}?',
        body:
            '${course.id} ${others.first.title} is already in $where. '
            'Adding it to ${semLabel(widget.sem)} removes that entry, and '
            'this one is the one that counts.$marks',
        action: 'Add here',
        cancel: 'Cancel',
      );
      if (!go || !context.mounted) return;
    }
    final total = semesterCredits(widget.held, widget.sem) + course.credits;
    if (AppSettings.instance.batch < firstUBatch &&
        total > maxSemesterCredits) {
      String f(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
      final go = await confirmDialog(
        context,
        title: 'Over ${f(maxSemesterCredits)} credits',
        body:
            'This takes ${semLabel(widget.sem)} to ${f(total)} credits. '
            'A semester can carry at most ${f(maxSemesterCredits)} unless '
            'the administration on your campus has approved more.',
        action: 'I have approval, add it',
      );
      if (!go) return;
    }
    if (context.mounted) Navigator.pop(context, course);
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow({
    required this.hit,
    required this.picked,
    required this.discipline,
    required this.onTap,
    required this.rating,
    required this.rated,
  });

  /// The course's counters; [rated] is false when no ratings are known.
  final ReviewStats? rating;
  final bool rated;
  final CourseHit hit;
  final bool picked;
  final String discipline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final held = hit.heldIn;
    final cr = formatCredits(hit.credits);
    final detail =
        held != null
            ? '${hit.id} · already in ${semLabel(held)}'
            : '${hit.id} · $cr credit${cr == '1' ? '' : 's'} · '
                '${categoryLabel(hit.category, discipline)}';
    // Held: a "not counted" card, surface at 55% with muted text (docs/topics/05_ui_and_routing.md
    // §2.1), in colour rather than an Opacity layer (docs/topics/05_ui_and_routing.md).
    return AppCard(
      onTap: onTap,
      color: held != null ? p.surface.withValues(alpha: 0.55) : null,
      radius: 17,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      border: picked ? BorderSide(color: p.text, width: 1.5) : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hit.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    color: held != null ? p.textMuted : p.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.caption.copyWith(color: p.textMuted),
                ),
                if (held == null && rated) _ratingLine(p),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          if (held != null)
            Text('ADDED', style: TypeScale.label.copyWith(color: p.textMuted))
          else
            Icon(
              picked ? Icons.check_circle_rounded : Icons.add_rounded,
              size: 22,
              color: picked ? p.text : p.textMuted,
            ),
        ],
      ),
    );
  }

  Widget _ratingLine(AppPalette p) {
    final r = rating;
    final style = TypeScale.caption.copyWith(color: p.textMuted);
    if (r == null || r.count == 0) return Text('No ratings yet', style: style);
    final avg = r.average!;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Stars(value: avg.round(), size: 13),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${avg.toStringAsFixed(1)} · ${r.count} review'
              '${r.count == 1 ? '' : 's'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// A 34 px circle with a 44 px hit area, for the sheet's Close and Back.
class _SheetCircle extends StatelessWidget {
  const _SheetCircle({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: 22,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: p.isDark ? p.surfaceSunken : const Color(0xFFE8E8E1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 15, color: p.icon),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The credits stepper's − and + : 42 px white boxes.
class _StepBox extends StatelessWidget {
  const _StepBox({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              icon,
              size: 19,
              color: onPressed == null ? p.textMuted : p.icon,
            ),
          ),
        ),
      ),
    );
  }
}
