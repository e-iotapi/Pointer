import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/prefetch/live_runner.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/settings_prefs.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/core/timetable/auto_fill.dart';
import 'package:cgpa_calculator/features/calendar/calendar_data.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/core/calendar/days.dart';

/// The calendar page's state and loads: what month, day and week it shows,
/// the timetable and the student's overrides, and the writes to them. The
/// page keeps the views, sheets and navigation.
class CalendarPageController {
  CalendarPageController({
    DateTime? today,
    this.timetables,
    String? campus,
    CalendarStore? calendar,
    this.prefs,
    this.pastStore,
  }) : today = today ?? DateTime.now(),
       _campus = campus,
       cal = calendar {
    month = DateTime(this.today.year, this.today.month);
    focus = dayStr(this.today);
  }

  final DateTime today;
  final TimetableStore? timetables;
  final String? _campus;
  final PrefsBox? prefs;
  final TimetableAdminStore? pastStore;

  late DateTime month;
  DateTime? selected;

  /// The date Week and Day show (a Week shows the one that holds it).
  late String focus;

  /// Campus rows tapped open to their whole title.
  final open = <String>{};
  Timetable? tt;
  CalendarStore? cal;
  Object? error;
  bool loaded = false;

  /// The courses were just put in for the student and the note is still up.
  bool added = false;

  TimetableStore? get store => timetables ?? timetableStore;
  String? get campus => _campus ?? viewCampus();
  String get todayStr => dayStr(today);
  CalendarState get state => cal?.state ?? const CalendarState();

  /// The saved copies, drawn first.
  void init() {
    final c = campus;
    cal ??= peekCalendarStore(selectedprofile);
    tt = c == null ? null : store?.peekCurrent(c);
  }

  /// Earlier semesters, read-only, each with the student's courses of that term
  /// (in memory only, nothing is stored). A semester is read only when the view
  /// reaches its dates.
  final past = <String, Timetable>{};
  final pastStates = <String, CalendarState>{};
  List<String>? _pastSems; // sems before the live one, newest first
  final _tried = <String>{};

  /// True when [from] (YYYY-MM-DD) is before the live semester starts.
  bool needsPast(String from) {
    final t = tt;
    return t != null && from.compareTo(t.semStart()) < 0;
  }

  /// A semester's usual first day (`2026-1` is August 2026, `2026-2` January 2027).
  static DateTime _semBegin(String sem) {
    final y = int.tryParse(sem.substring(0, 4)) ?? 2000;
    return sem.endsWith('-2') ? DateTime(y + 1, 1, 1) : DateTime(y, 7, 15);
  }

  /// Reads the earlier semesters that overlap [from]..[to] through the saved list
  /// (1 day) and semester (30 days) caches: 1 + chunks reads once a month per
  /// semester, none until the view reaches it. True when something new loaded.
  Future<bool> loadPast(String from, String to, {TimetableAdminStore? admin}) async {
    final t = tt, c = campus;
    if (t == null || c == null) return false;
    var any = false;
    try {
      final a = admin ?? pastStore ?? (roleStore == null ? null : TimetableAdminStore(roleStore!.db));
      if (a == null) return false; // no store yet: do not latch an empty list
      _pastSems ??= [
        for (final i in await a.pastSemesters(c))
          if (i.sem.compareTo(t.sem) < 0) i.sem,
      ];
      final f = parseDate(from), e = parseDate(to);
      for (final sem in _pastSems!) {
        final begin = _semBegin(sem);
        if (begin.isAfter(e) || begin.add(const Duration(days: 200)).isBefore(f)) continue;
        if (past.containsKey(sem) || !_tried.add(sem)) continue;
        final p = await a.semester(c, sem);
        if (p == null) continue;
        past[sem] = p;
        pastStates[sem] = CalendarState(
          campus: c,
          sem: sem,
          picks: autoPicks(p, allCourses(), AppSettings.instance.batch, all: true),
        );
        any = true;
      }
    } on Object {
      _tried.clear(); // a failed read may be tried again on the next step
    }
    return any;
  }

  int? _marker; // the timetable marker the last load ran against

  /// True when the saved head's timetable marker is not the one the last
  /// load saw: a live frame moved it, so load again (one read at most).
  bool get timetableMoved {
    final c = campus;
    return c != null && savedMarker(c, Paths.timetable) != _marker;
  }

  Future<void> load() async {
    final c = campus, s = store;
    _marker = c == null ? null : savedMarker(c, Paths.timetable);
    error = null;
    try {
      cal ??= await openCalendarStore(selectedprofile);
      if (c != null && s != null) {
        tt = await s.current(c) ?? tt;
        final t = tt;
        if (t != null && cal!.state.sem != t.sem) await cal!.adopt(c, t.sem);
        if (t != null) await autoFill(t);
      }
    } on Object catch (e) {
      error = e;
    }
    loaded = true;
  }

  static const _seenKey = 'calendar_autofill_seen';

  /// Every load: the student's courses not yet put in go in (a course added
  /// since the last visit too); the note says so the first time only.
  Future<void> autoFill(Timetable t) async {
    final c = cal!;
    final fresh = c.state.picks.isEmpty;
    await c.autoFill(autoPicks(t, allCourses(), AppSettings.instance.batch));
    final box = prefs ?? settingsBoxIfOpen();
    if (!fresh || c.state.picks.isEmpty || box?.get(_seenKey) == true) return;
    added = true;
    await box?.put(_seenKey, true);
  }

  /// Runs a write on the overrides; the error, or null when it went through.
  Future<Object?> write(Future<void> Function(CalendarStore c) f) async {
    final c = cal;
    if (c == null) return null;
    try {
      await f(c);
    } on Object catch (e) {
      return e;
    }
    return null;
  }

  /// Month view: [dir] months on. The day label would otherwise keep naming
  /// a date that is no longer on screen (BUG-24).
  void stepMonth(int dir) {
    month = DateTime(month.year, month.month + dir);
    selected = null;
  }

  /// Week or Day view: [days] on.
  void stepFocus(int days) => focus = addDays(focus, days);

  /// The published exam occurrence a Month eval stands for, or null.
  Occurrence? occurrenceFor(CalendarEntry e) {
    final d = dayStr(e.date);
    final kind = examKindOf(e.label) ?? OccKind.midsem;
    final own = examDates(calendarEntries(allEvaluatives()));
    return expandOccurrences(
      tt,
      state,
      from: d,
      to: d,
      examDates: own,
    ).where((o) => o.courseId == e.courseId && o.kind == kind).firstOrNull;
  }
}
