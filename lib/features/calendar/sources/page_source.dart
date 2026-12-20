import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';

/// What the calendar sources read: the page controller's loaded timetable and
/// the student's overrides, as getters, so a source never re-fetches. The page
/// passes `() => c.tt`, `() => c.state` and `c.load`.
abstract class PageSource implements CalendarSource {
  PageSource(this.tt, this.state, [this._load]);
  final Timetable? Function() tt;
  final CalendarState Function() state;
  final Future<void> Function()? _load;

  @override
  Stream<void>? get changes => null;
  @override
  Future<void> load() async => _load?.call();
  @override
  CalMark? mark(String date) => null;
  @override
  List<CalRowData> rows(CalQuery q) => const [];
  @override
  List<CalAction> actions(CalItem i) => const [];
  @override
  CalTab? get tab => null;
}
