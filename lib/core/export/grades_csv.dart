// Contains code from CGPA_Calculator by Srijen Raja (Apache License 2.0),
// modified by Siddharth Mishra. See NOTICE.
import 'dart:convert';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

String _csvCell(Object? v) {
  var s = v?.toString() ?? '';
  // Formula injection (BUG-45): a leading =, +, - or @ is a formula trigger
  // in Excel/Sheets. Prefix with ' so the cell is read as plain text.
  if (RegExp(r'^[=+\-@]').hasMatch(s)) s = "'$s";
  return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Builds a CSV of every saved course, both grade profiles included.
String buildGradesCsv() {
  final courses =
      Hive.box<Course>('coursesBox').values.toList()..sort((a, b) {
        final c = a.sem.compareTo(b.sem);
        return c != 0 ? c : a.id.compareTo(b.id);
      });

  final rows = <List<Object?>>[
    [
      'Course ID',
      'Title',
      'Credits',
      'Semester',
      'Discipline',
      'Type',
      '${AppSettings.instance.profile1} Grade',
      '${AppSettings.instance.profile1} Points',
      '${AppSettings.instance.profile2} Grade',
      '${AppSettings.instance.profile2} Points',
    ],
    for (final c in courses)
      [
        c.id,
        c.title,
        c.credits,
        c.sem,
        c.discipline,
        c.elective,
        gradecalc(c.grade1),
        c.grade1 < 0 ? '' : c.grade1,
        gradecalc(c.grade2),
        c.grade2 < 0 ? '' : c.grade2,
      ],
  ];

  return rows.map((r) => r.map(_csvCell).join(',')).join('\r\n');
}

/// Downloads the course list as a .csv file. Returns the filename used.
String exportGradesCsv() {
  final name =
      'CGPA_Grades_${DateTime.now().toIso8601String().split("T").first}.csv';
  // BOM so Excel opens UTF-8 correctly.
  final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(buildGradesCsv())];
  downloadBytes(bytes, name, 'text/csv;charset=utf-8');
  return name;
}
