import 'package:cgpa_calculator/core/live/live_heads.dart' show liveMoved;
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/app/routes.dart' show Routes, openRoute;
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/core/timetable/timetable_store.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/calendar/add_course_sheet.dart';
import 'package:cgpa_calculator/features/calendar/cal_sheet.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page_controller.dart';
import 'package:cgpa_calculator/features/calendar/calendar_data.dart';
import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/features/calendar/calendar_views.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/features/calendar/sources/campus_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/exams_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/mine_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/notice_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/timetable_source.dart';
import 'package:cgpa_calculator/features/calendar/class_sheet.dart';
import 'package:cgpa_calculator/features/calendar/timings_sheet.dart';
import 'package:cgpa_calculator/shared/calendar/calendar_rows.dart';
import 'package:cgpa_calculator/shared/calendar/calendar_tabs.dart';
import 'package:cgpa_calculator/shared/calendar/day_sheet.dart';
import 'package:cgpa_calculator/shared/calendar/month_grid.dart';
import 'package:cgpa_calculator/shared/calendar/week_view.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/offline_strip.dart';
import 'package:cgpa_calculator/shared/widgets/outlined_pill.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/core/storage/settings_prefs.dart';


enum _View { month, week, day }

/// What Month lists: everything, campus dates only, or evals only.
enum _Show { all, events, evals }

/// An earlier semester's class is read-only; custom events and marks stay tappable.
bool isPastClass(Occurrence o, Timetable? tt) =>
    tt != null && o.kind == OccKind.cls && o.date.compareTo(tt.semStart()) < 0;

/// Month, Week and Day over the published timetable, the student's own
/// changes and every dated part entered in Marks.
class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    this.today,
    this.timetables,
    this.campus,
    this.calendar,
    this.prefs,
    this.pastStore,
  });

  /// Earlier semesters' store; tests swap it.
  final TimetableAdminStore? pastStore;

  /// Defaults to now; fixed in tests.
  final DateTime? today;

  /// The timetable source, the campus and the overrides; tests swap them.
  final TimetableStore? timetables;
  final String? campus;
  final CalendarStore? calendar;

  /// Where the "we added your courses" notice remembers it was shown (the
  /// settings box); tests swap it.
  final PrefsBox? prefs;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late final _c = CalendarPageController(
    today: widget.today,
    timetables: widget.timetables,
    campus: widget.campus,
    calendar: widget.calendar,
    prefs: widget.prefs,
    pastStore: widget.pastStore,
  );

  _View _view = _View.month;
  _Show _show = _Show.all;

  // The page's own sources over this page's controller. Not registered through
  // FeatureModule.calendarSources: its no-argument factories cannot reach the
  // controller, and an eager factory would pull these files out of the
  // deferred page.
  late final _timetable = TimetableSource(() => _c.tt, () => _c.state);
  final _past = <String, TimetableSource>{};
  Iterable<TimetableSource> get _pastSources => [
    for (final sem in _c.past.keys)
      _past.putIfAbsent(sem, () => TimetableSource(() => _c.past[sem], () => _c.pastStates[sem]!)),
  ];
  late final _mine = MineSource(() => _c.tt, () => _c.state);
  late final _exams = ExamsSource(() => _c.tt, () => _c.state);
  late final _campus = CampusSource(() => _c.tt, () => _c.state);
  late final _notice = NoticeSource(
    () => _c.tt,
    () => _c.state,
    () => (
      added: _c.added,
      error: _c.error,
      published: _c.tt != null,
      loaded: _c.loaded,
      canLoad: _c.store != null && _c.campus != null,
    ),
    onGotIt: () async => setState(() => _c.added = false),
    onTryAgain: () async {
      setState(() => _c.loaded = false);
      await _load();
    },
  );

  @override
  void initState() {
    super.initState();
    _c.init();
    _load();
    liveMoved.addListener(_onLive);
  }

  @override
  void dispose() {
    liveMoved.removeListener(_onLive);
    super.dispose();
  }

  // A live frame moved the timetable: load again (the store reads only what
  // moved).
  void _onLive() {
    if (mounted && _c.timetableMoved) _load();
  }

  Future<void> _load() async {
    await _c.load();
    if (mounted) setState(() {});
    _ensurePast();
  }

  /// Runs a write on the overrides and redraws; a failure is said, not thrown.
  Future<void> _write(Future<void> Function(CalendarStore c) f) async {
    final e = await _c.write(f);
    if (e != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem(e))));
    }
    if (mounted) setState(() {});
  }

  Future<void> _openCourse(String id) async {
    final c = allCourses().where((c) => c.id == id).firstOrNull;
    if (c == null) return;
    await openRoute(context, Routes.course(id));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final titles = <String, Course>{for (final c in allCourses()) c.id: c};
    final today = dayStr(_c.today);
    final sel = _c.selected == null ? null : dayStr(_c.selected!);
    final evals = _show == _Show.events ? const <CalendarEntry>[] : _exams.entries();
    final rows = nextUp(
      exams: _exams,
      campus: _campus,
      today: today,
      sel: sel,
      entries: evals,
      evals: _show != _Show.events,
      events: _show != _Show.evals,
    );
    // The grid's dots: each day an eval or a campus date covers.
    final dotted = {
      for (final e in evals) e.date,
      if (_show != _Show.evals)
        for (var d = 1; d <= DateTime(_c.month.year, _c.month.month + 1, 0).day; d++)
          if (_campus.mark(dayStr(DateTime(_c.month.year, _c.month.month, d))) != null)
            DateTime(_c.month.year, _c.month.month, d),
    };
    var evalAt = 0;
    final rowWidgets = <Widget>[];
    for (final r in rows) {
      final e = r.entry, ev = r.event;
      rowWidgets.add(
        e != null
            ? _entry(p, e, titles[e.courseId], first: evalAt++ == 0)
            : CampusRow(
                from: ev!.from,
                title: ev.title,
                campus: _c.campus ?? '',
                open: _c.open.contains('${ev.from}|${ev.title}'),
                onTap: () => setState(() {
                  final key = '${ev.from}|${ev.title}';
                  _c.open.contains(key) ? _c.open.remove(key) : _c.open.add(key);
                }),
              ),
      );
    }

    final top = <Widget>[
      _header(p),
      const SizedBox(height: 12),
      KeyedSubtree(
        key: tourKey('cal.views'),
        child: CalendarTabs<_View>(
          tabs: const [
            (_View.month, 'Month'),
            (_View.week, 'Week'),
            (_View.day, 'Day'),
          ],
          value: _view,
          onChanged: (v) {
            setState(() => _view = v);
            _ensurePast();
          },
        ),
      ),
      if (_view != _View.month) _navRow(p),
      ..._notices(p),
    ];

    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Expanded(
                  child:
                      _view == _View.month
                          ? ListView(
                            padding: const EdgeInsets.fromLTRB(
                              18,
                              Space.lg,
                              18,
                              Space.lg,
                            ),
                            children: [
                              ...top,
                              const SizedBox(height: 13),
                              SegmentedPair<_Show>(
                                a: (_Show.all, 'All'),
                                b: (_Show.events, 'Events'),
                                c: (_Show.evals, 'Evals'),
                                value: _show,
                                height: 36,
                                onChanged: (v) => setState(() => _show = v),
                              ),
                              const SizedBox(height: 13),
                              MonthGrid(
                                month: _c.month,
                                today: _c.today,
                                selected: _c.selected,
                                next: upcoming(evals, _c.today).firstOrNull?.date,
                                dated: dotted,
                                onSelect: (d) => setState(
                                  () => _c.selected = _c.selected == d ? null : d,
                                ),
                              ),
                              const SizedBox(height: 13),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _c.selected == null
                                          ? 'Next up'
                                          : 'On ${_c.selected!.day} '
                                              '${monthNames[_c.selected!.month - 1].substring(0, 3)}',
                                      style: TypeScale.section.copyWith(
                                        color: p.text,
                                      ),
                                    ),
                                  ),
                                  if (_c.selected != null)
                                    TextButton(
                                      onPressed:
                                          () =>
                                              setState(() => _c.selected = null),
                                      child: Text(
                                        'Show all',
                                        style: TypeScale.button.copyWith(
                                          color: p.text,
                                        ),
                                      ),
                                    )
                                  else
                                    Text(
                                      '${rows.length} remaining',
                                      style: TypeScale.caption.copyWith(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: p.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: Space.sm),
                              if (rows.isEmpty)
                                Text(
                                  _show == _Show.events
                                      ? 'No campus dates here.'
                                      : 'Dates you add to parts in Marks show up here.',
                                  style: TypeScale.body.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: p.textMuted,
                                  ),
                                ),
                              for (final r in rowWidgets) ...[
                                r,
                                const SizedBox(height: Space.sm),
                              ],
                            ],
                          )
                          : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  Space.lg,
                                  18,
                                  0,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: top,
                                ),
                              ),
                              const SizedBox(height: Space.sm),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: _timeView(),
                                ),
                              ),
                            ],
                          ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, Space.md),
                  child: OfflineStrip(pending: () => Sync.hasUnsynced),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Week / Day: what is in view, a Today pill and the two chevrons.
  Widget _navRow(AppPalette p) {
    final onToday = _c.focus == _c.todayStr;
    final week = _view == _View.week;
    final a = parseDay(mondayOf(_c.focus)), b = a.add(const Duration(days: 6));
    final m = monthNames[b.month - 1].substring(0, 3);
    final range = a.month == b.month
        ? '${a.day} – ${b.day} $m'
        : '${a.day} ${monthNames[a.month - 1].substring(0, 3)} – ${b.day} $m';
    Widget chevron(IconData i, String tip, VoidCallback f) => CircleIconButton(
      icon: i,
      tooltip: tip,
      onPressed: f,
      size: 38,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  week ? 'Week of' : 'Showing',
                  style: TypeScale.caption.copyWith(color: p.textMuted),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    week ? range : dateLabel(_c.focus),
                    maxLines: 1,
                    style: TypeScale.title.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.2,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            enabled: !onToday,
            child: Material(
              color: Colors.transparent,
              shape: StadiumBorder(side: BorderSide(color: p.outline)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onToday
                    ? null
                    : () {
                        setState(() => _c.focus = _c.todayStr);
                        _ensurePast();
                      },
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  child: Text(
                    'Today',
                    style: TypeScale.body.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: onToday ? p.textMuted : p.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          chevron(Icons.chevron_left_rounded, 'Previous $_unit', () => _step(-1)),
          const SizedBox(width: 8),
          chevron(Icons.chevron_right_rounded, 'Next $_unit', () => _step(1)),
        ],
      ),
    );
  }

  List<Widget> _notices(AppPalette p) {
    final q = CalQuery(from: _c.todayStr, to: _c.todayStr, today: _c.todayStr);
    Widget pill(CalRowData r) => Align(
      alignment: Alignment.centerLeft,
      child: OutlinedPill(
        label: _notice.actionFor(r.actionId!)!.label,
        onPressed: () => _notice.actionFor(r.actionId!)!.run?.call(),
      ),
    );
    return [
      for (final r in _notice.rows(q))
        if (r.itemId == 'notice:unpublished')
          Note(r.label)
        else ...[
          const SizedBox(height: Space.sm),
          Notice(
            text: TextSpan(text: r.label),
            warning: r.itemId == 'notice:error',
          ),
          const SizedBox(height: Space.sm),
          pill(r),
        ],
    ];
  }

  /// Reads the earlier semester under the visible dates when they are before the live one.
  void _ensurePast() {
    if (_view == _View.month) return; // Month does not draw earlier semesters
    final from = _view == _View.week ? mondayOf(_c.focus) : _c.focus;
    if (!_c.needsPast(from)) return;
    final to = _view == _View.week ? addDays(from, 6) : from;
    _c.loadPast(from, to).then((any) => mounted && any ? setState(() {}) : null);
  }

  void _step(int dir) {
    setState(() {
      switch (_view) {
        case _View.month:
          _c.stepMonth(dir);
        case _View.week:
          _c.stepFocus(7 * dir);
        case _View.day:
          _c.stepFocus(dir);
      }
    });
    _ensurePast();
  }

  Widget _entry(AppPalette p, CalendarEntry e, Course? course, {required bool first}) => EntryRow(
    date: e.date,
    label: e.label,
    sub: course == null ? e.courseId : '${displayTitle(course.id, course.title)} · ${course.id}',
    soon: soonLabel(e.date, _c.today),
    trailing: e.time ?? '${marks2(e.weight)}%',
    first: first,
    onTap: () => _entryTap(e),
  );

  String get _unit => switch (_view) { _View.month => 'month', _View.week => 'week', _View.day => 'day' };

  /// Week (Mon-Sun: some evals are on a Sunday) or Day.
  Widget _timeView() {
    final week = _view == _View.week;
    final from = week ? mondayOf(_c.focus) : _c.focus;
    final to = week ? addDays(from, 6) : _c.focus;
    final t = _c.tt;
    final data = weekData(
      timed: [_timetable, ..._pastSources, _mine],
      exams: _exams,
      campus: _campus,
      from: from,
      to: to,
      today: _c.todayStr,
      academic: _c.cal == null || showAcademic(_c.cal!),
      live: t != null && (_c.state.sem.isEmpty || _c.state.sem == t.sem),
    );
    final timed = data.timed, allDay = data.allDay;
    final dates = [
      if (week) for (var i = 0; i < 7; i++) addDays(from, i) else from,
    ];
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 250) _step(v < 0 ? 1 : -1);
      },
      child: WeekView(
        key: ValueKey('$_view|$from'),
        dates: dates,
        occs: timed,
        allDay: allDay,
        today: _c.todayStr,
        now: () => widget.today ?? DateTime.now(),
        onBlock: _blockTap,
        dim: (o) => isPastClass(o, _c.tt),
        onAllDay: (d) => _allDaySheet(d, allDay[d] ?? const [], [
          for (final o in timed)
            if (o.date == d && o.kind != OccKind.cls && o.kind != OccKind.custom && o.kind != OccKind.event) o,
        ]),
      ),
    );
  }

  /// The all-day lines of [date]. [exams] are the student's own midsem, compre
  /// and Marks-time blocks that day, listed under the campus-wide exam event.
  Future<void> _allDaySheet(String date, List<AllDayItem> items, List<Occurrence> exams) async {
    final r = await showDaySheet(context, date, items, exams);
    if (!mounted) return;
    if (r is String) {
      await _openCourse(r);
    } else if (r is AllDayItem) {
      await _markTime(r.courseId!, r.part!, date);
    } else if (r is Occurrence) {
      await _blockTap(r);
    }
  }

  /// A Month eval opens what Week opens for it: a published exam its class
  /// sheet, a Marks date its time sheet. Both offer Open course.
  Future<void> _entryTap(CalendarEntry e) async {
    final d = dayStr(e.date);
    if (e.time == null) return _markTime(e.courseId, e.label, d);
    final o = _c.occurrenceFor(e);
    return o == null ? _openCourse(e.courseId) : _blockTap(o);
  }

  /// A date from Marks gets a start and end (or goes back to all day).
  Future<void> _markTime(String course, String label, String date) async {
    final key = markKey(course, label, date);
    final r = await showCalSheet<Object>(
      context,
      (_) => MarkTimeSheet(
        courseId: course,
        label: label,
        date: date,
        current: _c.state.markTimes[key],
        canOpenCourse: allCourses().any((c) => c.id == course),
      ),
    );
    if (r == null || !mounted) return;
    if (r == 'open') return _openCourse(course);
    if (r == 'clear') return _write((c) => c.clearMarkTime(key));
    final t = r as MarkTime;
    await _write((c) => c.setMarkTime(key, s: t.s, e: t.e));
  }

  Future<void> _add() async {
    final t = _c.tt;
    if (t == null) return;
    final r = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => AddSheet(
            timetable: t,
            state: _c.state,
            suggested: takingNow(),
            catalogue: [for (final m in catalog.master) (id: m.id, title: m.title)],
            today: _c.focus,
          ),
    );
    if (r is CoursePick) {
      if (r.course.sections.isEmpty) {
        await _ownTimes(t, r.course);
      } else {
        await _write((c) => c.addCourse(r.course, r.keys));
      }
      if (mounted && _view == _View.month) setState(() => _view = _View.week);
    } else if (r is CalendarCustom) {
      await _write((c) => c.addCustom(r));
    }
  }

  /// A course with no published timetable: the student types its times.
  Future<void> _ownTimes(Timetable t, TtCourse course) async {
    final r = await showCalSheet<List<OwnTime>>(
      context,
      (_) => TimingsSheet.own(
        course: course.id,
        existing: [for (final c in _c.state.custom) if (c.course == course.id) c],
      ),
    );
    if (r == null) return;
    await _write(
      (c) => c.setOwnCourse(
        course.id,
        course.title,
        r,
        from: t.semStart(),
        until: _c.state.repeatUntil[course.id] ?? t.lastClassworkDay(),
      ),
    );
  }

  Future<void> _blockTap(Occurrence o) async {
    if (isPastClass(o, _c.tt)) return;
    if (o.kind == OccKind.mark) return _markTime(o.courseId, o.title, o.date);
    final act = await showCalSheet<Object>(
      context,
      (_) => ClassSheet(
        occ: o,
        timetable: _c.tt,
        state: _c.state,
        canOpenCourse: allCourses().any((c) => c.id == o.courseId),
      ),
    );
    if (act == null || !mounted) return;
    final sk = o.sectionKey;
    if (act is String) {
      if (sk != null) await _write((c) => c.setSection(o.courseId, sk, act));
      return;
    }
    switch (act as ClassAct) {
      case ClassAct.open:
        await _openCourse(o.courseId);
      case ClassAct.changeTime:
        if (o.kind == OccKind.custom && _c.tt != null) {
          return _ownTimes(_c.tt!, TtCourse(id: o.courseId, title: o.title));
        }
        final sec = sectionOf(_c.tt, o);
        if (sec == null || sk == null) return;
        final r = await showCalSheet<TimingsResult>(
          context,
          (_) => TimingsSheet(sectionKey: sk, section: sec, state: _c.state),
        );
        if (r == null) return;
        await _write((c) async {
          if (r.set.isNotEmpty) await c.setSlotOverrides(r.set);
          for (final k in r.reset) {
            await c.resetSlot(k);
          }
        });
      case ClassAct.reset:
        await _write((c) async {
          for (final k in _c.state.slotOverrides.keys.toList()) {
            if (k.startsWith('$sk|')) await c.resetSlot(k);
          }
        });
      case ClassAct.repeat:
        final t = _c.tt;
        final cur = _c.state.repeatUntil[o.courseId] ?? t?.lastClassworkDay() ?? o.date;
        final d = await showDatePicker(
          context: context,
          initialDate: parseDate(cur),
          firstDate: parseDate(o.date),
          lastDate: parseDate(o.date).add(const Duration(days: 730)),
        );
        if (d != null) await _write((c) => c.setRepeatUntil(o.courseId, dayStr(d)));
      case ClassAct.removeOne:
        if (await confirmRemove(
          context,
          title: 'Remove this day?',
          body: '${o.courseId} on ${dateLabel(o.date)} leaves your calendar. '
              'Your grades stay.',
        )) {
          await _write((c) => c.removeOccurrence(slotOf(o), o.date));
        }
      case ClassAct.removeCourse:
        if (await confirmRemove(
          context,
          title: 'Remove ${o.courseId} from your timetable?',
          body: 'This only hides it from the timetable. Your grades stay.',
        )) {
          await _write((c) => c.removeCourse(o.courseId));
        }
      case ClassAct.hideExams:
        await _write((c) => c.setExamsShown(o.courseId, false));
      case ClassAct.removeCustom:
        if (await confirmRemove(
          context,
          title: 'Remove this event?',
          body: '${o.title} leaves your calendar.',
        )) {
          await _write((c) => c.removeCustom(o.id.split('|')[1]));
        }
    }
  }

  /// The month chevrons only on Month; Week and Day have their own row.
  Widget _header(AppPalette p) {
    final f = parseDay(_c.focus);
    final title = _view == _View.month
        ? '${monthNames[_c.month.month - 1].substring(0, 3)} ${_c.month.year}'
        : '${monthNames[f.month - 1].substring(0, 3)} ${f.year}';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Coming up',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TypeScale.caption.copyWith(fontSize: 12, color: p.textMuted),
              ),
              // Scales down rather than cutting "September 2026" at 320
              // (T9.1).
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  style: TypeScale.title.copyWith(fontSize: 24, color: p.text),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        if (_c.tt != null && _c.cal != null) ...[
          CircleIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Add',
            onPressed: _add,
            size: 40,
            filled: true,
          ),
          const SizedBox(width: 7),
        ],
        if (_view == _View.month) ...[
          CircleIconButton(
            icon: Icons.chevron_left_rounded,
            tooltip: 'Previous month',
            onPressed: () => _step(-1),
            size: 40,
          ),
          const SizedBox(width: 7),
          CircleIconButton(
            icon: Icons.chevron_right_rounded,
            tooltip: 'Next month',
            onPressed: () => _step(1),
            size: 40,
          ),
          const SizedBox(width: 7),
        ],
        CircleIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          size: 40,
        ),
      ],
    );
  }
}
