import 'package:cgpa_calculator/core/models/course_graph.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/seed.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

/// Copies every Actual grade onto the Expected profile, across all semesters.
Future<void> copyGrades() => copyProfile(1, 2);

/// Fills the course box for the chosen discipline, replacing the old plan.
Future<void> initializeCourses() async {
  var settingsBox = await Hive.openBox('settingsBox');
  final coursesBox = await Hive.openBox<Course>('coursesBox');
  AppSettings.attach(settingsBox);
  loadPinnedCategories(settingsBox);
  final rows = chartRows(AppSettings.instance.batch);
  if (erase == 1) {
    await coursesBox.clear();
    await coursesBox.putAll({
      for (final c in seedCourses(AppSettings.instance.discipline, rows))
        c.id: c,
    });
    AppSettings.instance.saveSort();
  } else if (erase == 0) {
    if (AppSettings.instance.degreeSelected &&
        needsSeed(AppSettings.instance.discipline, coursesBox.values)) {
      await coursesBox.putAll({
        for (final c in seedCourses(AppSettings.instance.discipline, rows))
          c.id: c,
      });
      AppSettings.instance.saveSort();
    }
  } else if (erase == 2) {
    final plan = reseedSecondHalf(
      AppSettings.instance.discipline,
      coursesBox.toMap(),
      rows,
    );
    await coursesBox.deleteAll(plan.drop);
    await coursesBox.putAll({for (final c in plan.add) c.id: c});
  }
  await placeDualPracticeSchool(coursesBox, AppSettings.instance.discipline);
}

/// Writes [course] to the course box under its id.
Future<void> addOrUpdateCourse(Course course) async {
  try {
    var box = Hive.box<Course>('coursesBox');
    await saveCourse(course);
    await box.flush();
  } catch (e) {
    // Nothing to save: the box is not open.
  }
}

/// Saves [course], then deletes every other-semester copy of the same course
/// (the repeat replaces it). Save first: a failure leaves the old copy, never
/// neither. Then the course's marks are cleared (keyed by course id, they
/// must not carry over to the new attempt).
Future<void> addCourseReplacingRepeats(Course course) async {
  final box = Hive.box<Course>(coursesBoxName);
  bool repeat(Course c) =>
      c.sem != course.sem &&
      (sameCourseId(c.id, course.id) || courseGraph.same(c.id, course.id));
  final old = {
    for (final e in box.toMap().entries)
      if (repeat(e.value)) e.key: e.value.id,
  };
  await saveCourse(course);
  // The old copy may have sat under the id key the new one just took.
  final gone = [
    for (final k in old.keys)
      if (box.get(k) case final c? when repeat(c)) k,
  ];
  if (old.isEmpty) return;
  if (gone.isNotEmpty) await box.deleteAll(gone);
  await box.flush();
  if (Hive.isBoxOpen(marksBoxName)) {
    for (final id in {course.id, ...old.values}) {
      await clearMarks(id);
    }
  }
}

/// Clears the grades of [sem]'s courses under profile id [profile].
Future<void> clearSemesterGrades(String sem, int profile) async {
  try {
    var box = Hive.box<Course>('coursesBox');
    List<Course> courses = box.values.where((c) => c.sem == sem).toList();
    for (var course in courses) {
      Course updatedCourse = course.withGrade(profile, -2);
      await saveCourse(updatedCourse);
    }
    await box.flush();
  } catch (e) {
    // Nothing to save: the box is not open.
  }
}
