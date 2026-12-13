import 'package:cgpa_calculator/core/calendar/item.dart';

/// Which kinds the page shows.
enum CalFilter { all, evals, classes, events }

/// The Classes chip is not offered until the owner says so (A2 of
/// `spec_calendar_and_tiers`); the enum value and [applyFilter] already work.
const showClassesFilter = false;

/// Items of the kinds [f] shows: All = everything.
List<CalItem> applyFilter(List<CalItem> items, CalFilter f) => switch (f) {
  CalFilter.all => items,
  CalFilter.evals => [
    for (final i in items)
      if (i.kind == CalKind.eval) i,
  ],
  CalFilter.classes => [
    for (final i in items)
      if (i.kind == CalKind.cls) i,
  ],
  CalFilter.events => [
    for (final i in items)
      if (i.kind == CalKind.event) i,
  ],
};

/// What Month lists under [f]: classes are never listed in Month (they show
/// only in Week and Day), as today.
List<CalItem> monthRows(List<CalItem> items, CalFilter f) => [
  for (final i in applyFilter(items, f))
    if (i.kind != CalKind.cls) i,
];
