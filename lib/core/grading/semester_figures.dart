import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

GpaTally _semTally(String sem, Profile p) => semesterTally(
  Hive.box<Course>('coursesBox').values,
  sem: sem,
  discipline: AppSettings.instance.discipline,
  profile: p,
);

GpaTally _cumTally(Profile p) => cumulativeTally(
  Hive.box<Course>('coursesBox').values,
  discipline: AppSettings.instance.discipline,
  profile: p,
);

/// SGPA of [s] for the selected profile, rounded; -3.0 if no profile.
double sgcalc(String s) {
  final p = Profile.fromId(selectedprofile);
  return p == null ? -3.0 : _semTally(s, p).rounded;
}

/// CGPA for the selected profile, rounded; -3.0 if no profile.
double cgcalc() {
  final p = Profile.fromId(selectedprofile);
  return p == null ? -3.0 : _cumTally(p).rounded;
}

/// Credits shown beside the SGPA/CGPA, per profile, into the scred/ccred
/// globals.
void creditTotals() {
  scred1 = _semTally(AppSettings.instance.sem, Profile.actual).shownCredits;
  scred2 = _semTally(AppSettings.instance.sem, Profile.expected).shownCredits;
  ccred1 = _cumTally(Profile.actual).shownCredits;
  ccred2 = _cumTally(Profile.expected).shownCredits;
}
