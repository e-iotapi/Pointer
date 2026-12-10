// The scale a course is graded out of ("Graded out of", e.g. 200), set by
// whoever maintains the course's structure. Every offering save and scale
// read in the UI goes through this file; `Offering.outOf` stores it and
// core/grading/official_scheme.dart carries it to students
// (docs/topics/02_data_sync_and_hive.md).
import 'package:cgpa_calculator/core/models/offering.dart';

/// The units marks and the stored course average are kept in: percent for a
/// weighted course, marks out of the total otherwise. Mirrors
/// `CourseSummary.courseTotal` in core/grading/marks.dart.
double courseUnits({required bool weighted, required double totalMarks}) =>
    weighted ? 100 : totalMarks;

/// What a manager types the course average out of.
double scaleOf(Offering o) =>
    o.outOf ?? courseUnits(weighted: o.weighted, totalMarks: o.totalMarks);

/// A typed average (0–[scale]) in stored course units.
double toStored(double shown, {required double scale, required double units}) =>
    scale == 0 ? shown : shown * units / scale;

/// A stored average (course units) on the manager's [scale].
double toShown(double stored, {required double scale, required double units}) =>
    units == 0 ? stored : stored * scale / units;
