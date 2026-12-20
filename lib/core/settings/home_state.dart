import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:flutter/foundation.dart';

/// The current semester's GPA under the selected profile.
double sgpa = 0.00;

/// The cumulative GPA under the selected profile.
double cgpa = 0.00;

/// The id of the profile whose grades the screens show.
int selectedprofile = 1;

/// Credits shown for the current semester under profiles 1 and 2.
double scred1 = 0;
double scred2 = 0;

/// Credits shown cumulatively under profiles 1 and 2.
double ccred1 = 0;
double ccred2 = 0;

/// Legacy counter of grade erasures.
int erase = 0;

/// Actual and Expected, plus three profiles that only Compare shows.
const profileCount = 5;

/// Every profile's name, profile 1 first.
List<String> get profileNames => [
  AppSettings.instance.profile1,
  AppSettings.instance.profile2,
  ...AppSettings.instance.moreProfiles,
];

/// Bumped by a screen opened from Home when Home must redraw on return
/// (the calendar: a changed timetable shows in the schedule).
final homeStale = ValueNotifier<int>(0);
