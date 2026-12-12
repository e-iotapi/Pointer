/// The device-only calendar overrides: the lazily opened Hive box `calendar`.
library;

import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:hive_ce/hive.dart';

const calendarBoxName = 'calendar';

/// Opens the calendar box (never before the first frame: only the Calendar
/// and Settings call this) and reads [profile]'s overrides.
Future<CalendarStore> openCalendarStore(int profile) async => CalendarStore(
  Hive.isBoxOpen(calendarBoxName)
      ? Hive.box(calendarBoxName)
      : await Hive.openBox(calendarBoxName),
  profile: profile,
);

/// The same, when the box is already open; null otherwise.
CalendarStore? peekCalendarStore(int profile) =>
    Hive.isBoxOpen(calendarBoxName)
        ? CalendarStore(Hive.box(calendarBoxName), profile: profile)
        : null;
