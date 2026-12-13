/// What the calendar draws. Pure Dart: dates are local `YYYY-MM-DD` strings,
/// times are minutes since midnight (see `days.dart`).
library;

enum CalKind { cls, eval, event }

/// A weekly repeat: every [isoWeekday] (1 = Monday) from the item's date up to
/// and including [until] (null = no end), except the dates in [exceptions].
/// Kept RRULE-able (`FREQ=WEEKLY;BYDAY=..;UNTIL=..;EXDATE=..`) for external
/// sync later; nothing converts it yet.
class CalRepeat {
  const CalRepeat({
    required this.isoWeekday,
    this.until,
    this.exceptions = const {},
  });
  final int isoWeekday;
  final String? until;
  final Set<String> exceptions;
}

class CalItem {
  const CalItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.date,
    this.courseId,
    this.start,
    this.end,
    this.endDate,
    this.repeat,
    this.payload,
  });

  /// Stable across loads and devices, namespaced by source:
  /// `tt:CS F111|L1|2026-09-08`, `ev:CS F111|compre`, `camp:<hash>`,
  /// `my:<uuid>`, `notice:<id>`. External sync keys on it.
  final String id;
  final CalKind kind;

  /// The one course identity (`Course.id`), null for non-course items.
  final String? courseId;
  final String title;
  final String date;

  /// Minutes since midnight; both null = all day. A timed item never crosses
  /// midnight.
  final int? start, end;

  /// Last day of a multi-day item (inclusive); null = one day.
  final String? endDate;
  final CalRepeat? repeat;

  /// The source's own object, for its tap action.
  final Object? payload;

  bool get allDay => start == null || end == null;
}

/// A day-cell dot: a colour [token] (a theme token name, not a colour) and a
/// [count].
class CalMark {
  const CalMark(this.token, [this.count = 1]);
  final String token;
  final int count;
}

/// One line of the day sheet, as data: the shared layer
/// (the shared layer) draws it. [actionId] names one of the source's
/// `actions`.
class CalRowData {
  const CalRowData({
    required this.label,
    required this.sort,
    this.itemId,
    this.actionId,
  });
  final String label;
  final int sort;
  final String? itemId, actionId;
}

/// A sheet action (move, remove, add time, open course).
class CalAction {
  const CalAction({required this.id, required this.label, this.run});
  final String id;
  final String label;
  final Future<void> Function()? run;
}

/// An extra tab a source asks the page for.
class CalTab {
  const CalTab({required this.id, required this.label});
  final String id;
  final String label;
}
