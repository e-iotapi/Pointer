import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';

/// [id]'s catalogue title, else the title on the student's own course (a
/// manual add or an old name), else empty.
String courseTitle(String id) =>
    catalog.master.where((m) => m.id == id).firstOrNull?.title ??
    allCourses().where((c) => c.id == id).firstOrNull?.title ??
    '';
