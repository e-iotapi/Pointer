import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/filter.dart';

/// What a source is asked for: days [from] to [to] inclusive. [today] is passed
/// in, never read from the clock.
class CalQuery {
  const CalQuery({
    required this.from,
    required this.to,
    required this.today,
    this.filter = CalFilter.all,
  });
  final String from, to, today;
  final CalFilter filter;
}

/// A plug-in that feeds the calendar. A feature adds one through
/// `FeatureModule.calendarSources`; the core knows no feature.
abstract class CalendarSource {
  /// `timetable`, `exams`, `campus`, `mine`, `notices`.
  String get id;

  /// Fires when [items] changed (redraw trigger); null if it never does.
  /// A `Listenable` adapter, if a widget wants one, lives in the shared layer.
  Stream<void>? get changes;

  /// Idempotent; reads the cache first.
  Future<void> load();

  /// Pure over what [load] left in memory.
  List<CalItem> items(CalQuery q);

  /// The day-cell dot, null for none.
  CalMark? mark(String date);

  /// Day-sheet rows for the query's days.
  List<CalRowData> rows(CalQuery q);

  /// Sheet actions for [i].
  List<CalAction> actions(CalItem i);

  /// An optional extra page tab.
  CalTab? get tab;
}

/// The sources by id, in registration order.
class CalendarRegistry {
  CalendarRegistry([Iterable<CalendarSource> sources = const []]) {
    sources.forEach(add);
  }
  final _byId = <String, CalendarSource>{};

  void add(CalendarSource s) {
    if (_byId.containsKey(s.id)) {
      throw StateError('calendar source "${s.id}" registered twice');
    }
    _byId[s.id] = s;
  }

  CalendarSource? operator [](String id) => _byId[id];
  List<CalendarSource> get all => List.unmodifiable(_byId.values);
}
