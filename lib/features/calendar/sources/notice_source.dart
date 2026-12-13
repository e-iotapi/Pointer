import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/sources/page_source.dart';

/// What the page banners depend on (the controller's fields).
typedef NoticeState =
    ({bool added, Object? error, bool published, bool loaded, bool canLoad});

/// The page's banners as rows with no date. Row ids: `notice:added` (action
/// `got-it`), `notice:error` (a warning; action `try-again`),
/// `notice:unpublished`. Broadcast notices (`Paths.notices`) are not read yet:
/// adding them would show new things; the hook is [rows] and it adds none.
class NoticeSource extends PageSource {
  NoticeSource(
    Timetable? Function() tt,
    CalendarState Function() state,
    this._notice, {
    this.onGotIt,
    this.onTryAgain,
    Future<void> Function()? load,
  }) : super(tt, state, load);
  final NoticeState Function() _notice;
  final Future<void> Function()? onGotIt, onTryAgain;

  @override
  String get id => 'notices';

  @override
  List<CalItem> items(CalQuery q) => const [];

  @override
  List<CalRowData> rows(CalQuery q) {
    final n = _notice();
    return [
      if (n.added)
        const CalRowData(
          label:
              'We added your courses from the timetable. You can add or '
              'remove courses, or switch sections.',
          sort: 0,
          itemId: 'notice:added',
          actionId: 'got-it',
        ),
      if (!n.published && n.error != null)
        CalRowData(
          label: problem(n.error!),
          sort: 1,
          itemId: 'notice:error',
          actionId: 'try-again',
        )
      else if (!n.published && n.loaded && n.canLoad)
        const CalRowData(
          label: 'Timetable not published yet.',
          sort: 1,
          itemId: 'notice:unpublished',
        ),
    ];
  }

  /// The action a row's `actionId` names.
  CalAction? actionFor(String actionId) => switch (actionId) {
    'got-it' => CalAction(id: actionId, label: 'Got it', run: onGotIt),
    'try-again' => CalAction(id: actionId, label: 'Try again', run: onTryAgain),
    _ => null,
  };
}
