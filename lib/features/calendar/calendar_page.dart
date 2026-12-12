import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/app/routes.dart' show Routes, openRoute;
import 'package:cgpa_calculator/shared/widgets/timetable_view.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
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
import 'package:cgpa_calculator/features/calendar/calendar_time.dart';
import 'package:cgpa_calculator/features/calendar/class_sheet.dart';
import 'package:cgpa_calculator/features/calendar/timings_sheet.dart';
import 'package:cgpa_calculator/features/calendar/week_view.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/offline_strip.dart';
import 'package:cgpa_calculator/shared/widgets/outlined_pill.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/core/storage/settings_prefs.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

enum _View { month, week, day }

/// What Month lists: everything, campus dates only, or evals only.
enum _Show { all, events, evals }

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
  });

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
  );

  _View _view = _View.month;
  _Show _show = _Show.all;

  @override
  void initState() {
    super.initState();
    _c.init();
    _load();
  }

  Future<void> _load() async {
    await _c.load();
    if (mounted) setState(() {});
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
    final all = calendarEntries(allEvaluatives());
    final titles = <String, Course>{for (final c in allCourses()) c.id: c};
    final evals =
        _show == _Show.events ? <CalendarEntry>[] : evalEntries(_c.tt, _c.state, all, examDates(all));
    final events =
        _show == _Show.evals ? const <AcademicEvent>[] : _c.tt?.events ?? const <AcademicEvent>[];
    final shown =
        _c.selected == null
            ? upcoming(evals, _c.today)
            : evals.where((e) => e.date == _c.selected).toList();
    // Campus dates (the timetable's academic calendar) in the same list.
    final today = dayStr(_c.today);
    final sel = _c.selected == null ? null : dayStr(_c.selected!);
    final campusDays = [
      for (final ev in events)
        if (sel == null
            ? ev.last.compareTo(today) >= 0
            : ev.from.compareTo(sel) <= 0 && ev.last.compareTo(sel) >= 0)
          ev,
    ];
    // The grid's dots: each day an eval or a campus date covers.
    final dotted = {
      for (final e in evals) e.date,
      for (final ev in events)
        for (var d = ev.from; d.compareTo(ev.last) <= 0; d = addDays(d, 1))
          DateTime.parse(d),
    };
    final rows = <(String, int, Widget)>[
      for (final (i, e) in shown.indexed)
        (dayStr(e.date), i, _entry(p, e, titles[e.courseId], first: i == 0)),
      for (final (i, ev) in campusDays.indexed)
        (
          sel ?? (ev.from.compareTo(today) < 0 ? today : ev.from),
          i - 100000,
          _campusRow(p, ev),
        ),
    ]..sort((a, b) {
      final d = a.$1.compareTo(b.$1);
      return d != 0 ? d : a.$2.compareTo(b.$2);
    });

    final top = <Widget>[
      _header(p),
      const SizedBox(height: 12),
      KeyedSubtree(
        key: tourKey('cal.views'),
        child: _Tabs(
          tabs: const [
            (_View.month, 'Month'),
            (_View.week, 'Week'),
            (_View.day, 'Day'),
          ],
          value: _view,
          onChanged: (v) => setState(() => _view = v),
        ),
      ),
      if (_view != _View.month) _navRow(p),
      _actions(p),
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
                              _grid(p, dotted, upcoming(evals, _c.today).firstOrNull?.date),
                              const SizedBox(height: 13),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _c.selected == null
                                          ? 'Next up'
                                          : 'On ${_c.selected!.day} '
                                              '${_months[_c.selected!.month - 1]}',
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
                              for (final r in rows) ...[
                                r.$3,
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
                                  child: _timeView(all),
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

  /// Add (the boards leave it out; it keeps its place under the tabs).
  Widget _actions(AppPalette p) => _c.tt != null && _c.cal != null
      ? Padding(
          padding: const EdgeInsets.only(top: Space.sm),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              IntrinsicWidth(child: OutlinedPill(label: 'Add', onPressed: _add)),
              // Month only: Week and Day have no room above their grid at large text.
              if (_view == _View.month)
              IntrinsicWidth(
                child: OutlinedPill(
                  label: 'Past semesters',
                  onPressed: () => openRoute(
                    context,
                    '${Routes.pastSemesters}?live=${_c.tt!.sem}&campus=${_c.tt!.campus}',
                    () => PastSemestersPage(campus: _c.tt!.campus, liveSem: _c.tt!.sem),
                  ),
                ),
              ),
            ],
          ),
        )
      : const SizedBox.shrink();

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
                onTap: onToday ? null : () => setState(() => _c.focus = _c.todayStr),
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
    final published = _c.tt != null;
    return [
      if (_c.added) ...[
        const SizedBox(height: Space.sm),
        const Notice(
          text: TextSpan(
            text:
                'We added your courses from the timetable. You can add or '
                'remove courses, or switch sections.',
          ),
        ),
        const SizedBox(height: Space.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedPill(
            label: 'Got it',
            onPressed: () => setState(() => _c.added = false),
          ),
        ),
      ],
      if (!published && _c.error != null) ...[
        const SizedBox(height: Space.sm),
        Notice(text: TextSpan(text: problem(_c.error!)), warning: true),
        const SizedBox(height: Space.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedPill(
            label: 'Try again',
            onPressed: () {
              setState(() => _c.loaded = false);
              _load();
            },
          ),
        ),
      ] else if (!published && _c.loaded && _c.store != null && _c.campus != null)
        const Note('Timetable not published yet.'),
    ];
  }

  void _step(int dir) => setState(() {
    switch (_view) {
      case _View.month:
        _c.stepMonth(dir);
      case _View.week:
        _c.stepFocus(7 * dir);
      case _View.day:
        _c.stepFocus(dir);
    }
  });

  String get _unit => switch (_view) { _View.month => 'month', _View.week => 'week', _View.day => 'day' };

  /// Week (Mon-Sun: some evals are on a Sunday) or Day.
  Widget _timeView(List<CalendarEntry> all) {
    final week = _view == _View.week;
    final from = week ? mondayOf(_c.focus) : _c.focus;
    final to = week ? addDays(from, 6) : _c.focus;
    final own = examDates(all);
    final occs = expandOccurrences(_c.tt, _c.state, from: from, to: to, examDates: own);
    final academic = _c.cal == null || showAcademic(_c.cal!);
    final allDay = <String, List<AllDayItem>>{};
    void put(String d, AllDayItem i) => (allDay[d] ??= []).add(i);
    for (var d = from; d.compareTo(to) <= 0; d = addDays(d, 1)) {
      if (academic) {
        for (final e in eventsOn(_c.tt, d)) {
          if (e.kind == 'holiday') put(d, AllDayItem(e.title, 'holiday'));
        }
      }
    }
    final marks = marksInSpan(_c.tt, _c.state, all, occs, from: from, to: to);
    for (final e in marks.allDay) {
      put(
        dayStr(e.date),
        AllDayItem('${e.courseId} · ${e.label}', 'eval', courseId: e.courseId, part: e.label),
      );
    }
    final timed = <Occurrence>[...marks.timed];
    for (final o in occs) {
      if (o.kind != OccKind.event) {
        timed.add(o);
      } else if (academic) {
        put(o.date, AllDayItem(o.title, 'event'));
      }
    }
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
    final r = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, Space.md, 20, Space.lg),
              children: [
                Text(
                  dateLabel(date),
                  style: TypeScale.sheetTitle.copyWith(
                    color: AppPalette.of(context).text,
                  ),
                ),
                const SizedBox(height: Space.sm),
                for (final i in items) ...[
                  CardRow(
                    title: i.label,
                    titleLines: 4,
                    subtitle: switch (i.kind) {
                      'holiday' => 'Holiday',
                      'eval' => 'Added by you',
                      _ => 'Academic calendar · campus-wide',
                    },
                    onTap:
                        i.kind == 'eval'
                            ? () => Navigator.pop(context, i)
                            : i.courseId == null
                            ? null
                            : () => Navigator.pop(context, i.courseId),
                  ),
                  if (i.kind == 'event' && i.label.toLowerCase().contains('exam'))
                    for (final o in exams)
                      CardRow(
                        title: '${o.courseId} · ${o.kind == OccKind.mark ? o.title : o.kind == OccKind.compre ? 'Compre' : 'Midsem'}',
                        titleLines: 2,
                        subtitle: 'Your time · ${span(o.start, o.end)}',
                        onTap: () => Navigator.pop(context, o),
                      ),
                ],
              ],
            ),
          ),
    );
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
        ? '${_months[_c.month.month - 1]} ${_c.month.year}'
        : '${_months[f.month - 1]} ${f.year}';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What is coming',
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

  /// [dated]: the days that get a dot; [next]: the soonest eval, ringed.
  Widget _grid(AppPalette p, Set<DateTime> dated, DateTime? next) {
    final first = _c.month;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final today = DateTime(_c.today.year, _c.today.month, _c.today.day);
    final label = TypeScale.label.copyWith(fontSize: 9.5, color: p.textMuted);

    Widget cell(int day) {
      final d = DateTime(first.year, first.month, day);
      final past = d.isBefore(today);
      final isToday = d == today;
      final marked = _c.selected == d || (_c.selected == null && next == d);
      final has = dated.contains(d);
      final fg =
          isToday
              ? p.onInverse
              : marked
              ? p.onHero
              // Board `Calendar`: days gone by fade back.
              : past
              ? p.navIcon
              : p.icon;
      return Semantics(
        button: true,
        selected: _c.selected == d,
        label:
            '$day ${_months[first.month - 1]}'
            '${has ? ', has dated work' : ''}${isToday ? ', today' : ''}',
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => setState(() => _c.selected = _c.selected == d ? null : d),
          child: SizedBox(
            height: 38,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      isToday
                          ? p.inverse
                          : marked
                          ? p.hero
                          : null,
                ),
                // Scales down rather than overflowing at large text sizes.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$day',
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight:
                              isToday || marked || has
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      if (has && !isToday && !marked)
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: past ? p.navIcon : p.text,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final cells = [
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++) cell(d),
    ];
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(d, textAlign: TextAlign.center, style: label),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < cells.length; r += 7)
            Row(
              children: [
                for (var c = r; c < r + 7; c++)
                  Expanded(
                    child: c < cells.length ? cells[c] : const SizedBox(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Board FlS_Calendar: an academic-calendar date in Next up.
  Widget _campusRow(AppPalette p, AcademicEvent ev) {
    final d = DateTime.parse(ev.from);
    final campus = _c.campus ?? '';
    final key = '${ev.from}|${ev.title}';
    final open = _c.open.contains(key);
    return AppCard(
      onTap: () => setState(() => open ? _c.open.remove(key) : _c.open.add(key)),
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                Text(
                  '${d.day}',
                  style: TypeScale.section.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                Text(
                  _months[d.month - 1].substring(0, 3).toUpperCase(),
                  style: TypeScale.label.copyWith(
                    fontSize: 8,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: p.divider,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ev.title,
                  maxLines: open ? null : 1,
                  overflow: open ? null : TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Academic calendar'
                  '${campus.isEmpty ? '' : ' · ${campus[0].toUpperCase()}${campus.substring(1)}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Container(
            height: 22,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: p.chipFill,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              'CAMPUS',
              style: TypeScale.label.copyWith(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: p.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entry(
    AppPalette p,
    CalendarEntry e,
    Course? course, {
    required bool first,
  }) {
    final soon = soonLabel(e.date, _c.today);
    final tone = p.gradeTone('C');
    final sub =
        course == null
            ? e.courseId
            : '${displayTitle(course.id, course.title)} · ${course.id}';
    return AppCard(
      onTap: () => _entryTap(e),
      radius: Radii.row - 2,
      border: first ? BorderSide(color: p.border, width: 1.5) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(
                  '${e.date.day}',
                  style: TypeScale.section.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                Text(
                  _months[e.date.month - 1].substring(0, 3).toUpperCase(),
                  style: TypeScale.label.copyWith(
                    fontSize: 9,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: p.divider,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          if (soon != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: tone.fill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                soon,
                style: TypeScale.label.copyWith(
                  fontSize: 9.5,
                  color: tone.text,
                ),
              ),
            )
          else
            Text(
              e.time ?? '${marks2(e.weight)}%',
              style: TypeScale.caption.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: p.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

/// The Month / Week / Day track (board FlS_Calendar): 44 tall, ink selected.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.tabs, required this.value, required this.onChanged});

  final List<(_View, String)> tabs;
  final _View value;
  final ValueChanged<_View> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.chipFill,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final (v, label) in tabs)
            Expanded(
              child: Semantics(
                selected: v == value,
                button: true,
                child: Material(
                  color: v == value ? p.inverse : Colors.transparent,
                  borderRadius: BorderRadius.circular(19),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(19),
                    onTap: () => onChanged(v),
                    child: Center(
                      child: Text(
                        label,
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: v == value ? FontWeight.w700 : FontWeight.w600,
                          color: v == value ? p.onInverse : p.icon,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
