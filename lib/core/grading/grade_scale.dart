import 'package:cgpa_calculator/core/grading/grade_config.dart';

/// Grades are stored on a course as ints: the grade point for letter grades,
/// and a negative code for everything that carries no points.
abstract final class GradeCode {
  /// Not cleared.
  static const nc = -1;

  /// Blank: no grade entered yet.
  static const clr = -2;

  /// Graded-and-passed with no points. Counted in credits shown, never in
  /// the GPA denominator.
  static const gd = -3;

  /// Rendered as a dash.
  static const dash = -5;

  /// Registration cancelled (RC).
  static const rc = -6;

  /// Withdrawn.
  static const w = -7;

  /// In progress: counts toward the degree, never toward the CGPA. Distinct
  /// from [clr], which counts nowhere.
  static const ongoing = -8;

  /// Excellent: no grade points.
  static const excellent = -9;

  /// Outstanding: no grade points.
  static const outstanding = -10;

  /// Very Good: no grade points.
  static const veryGood = -11;

  /// Good: no grade points.
  static const good = -12;

  /// Above Average: no grade points.
  static const aboveAverage = -13;

  /// Average: no grade points.
  static const average = -14;

  /// Below Average: no grade points.
  static const belowAverage = -15;

  /// Fair: no grade points.
  static const fair = -16;

  /// Poor: no grade points.
  static const poor = -17;

  /// Acceptable: no grade points.
  static const acceptable = -18;

  /// Unacceptable: no grade points.
  static const unacceptable = -19;

  /// S: no grade points.
  static const satisfactory = -20;

  /// U: no grade points.
  static const unsatisfactory = -21;

  /// Continuing: no grade points.
  static const continuing = -22;

  /// AU: no grade points.
  static const au = -23;

  /// GA: no grade points.
  static const ga = -24;

  /// TGA: no grade points.
  static const tga = -25;

  /// I: no grade points.
  static const incomplete = -26;

  /// RRA: no grade points.
  static const rra = -27;

  /// What [reversegradecalc] returns for an unknown letter.
  static const unknown = -100;
}

/// Codes set to count toward the degree in config/grades.toml.
final creditGrades = <int>{
  for (final e in gradeConfig.entries)
    if (e.value && gradeValues[e.key] != null) gradeValues[e.key]!,
};

/// Whether grade [g] earns its credits without grade points: GD, or a grade
/// set true in config/grades.toml. Such credits count toward the degree
/// (credits shown, degree audit, minors, forecast), never in the CGPA.
bool creditsWithoutPoints(int g) =>
    g == GradeCode.gd || creditGrades.contains(g);

/// Letter → stored value, for every grade the app accepts.
const gradeValues = <String, int>{
  'A': 10,
  'A-': 9,
  'B': 8,
  'B-': 7,
  'C': 6,
  'C-': 5,
  'D': 4,
  'E': 2,
  'NC': GradeCode.nc,
  'CLR': GradeCode.clr,
  'GD': GradeCode.gd,
  'RC': GradeCode.rc,
  'W': GradeCode.w,
  'ONG': GradeCode.ongoing,
  'Excellent': GradeCode.excellent,
  'Outstanding': GradeCode.outstanding,
  'Very Good': GradeCode.veryGood,
  'Good': GradeCode.good,
  'Above Average': GradeCode.aboveAverage,
  'Average': GradeCode.average,
  'Below Average': GradeCode.belowAverage,
  'Fair': GradeCode.fair,
  'Poor': GradeCode.poor,
  'Acceptable': GradeCode.acceptable,
  'Unacceptable': GradeCode.unacceptable,
  'S': GradeCode.satisfactory,
  'U': GradeCode.unsatisfactory,
  'Continuing': GradeCode.continuing,
  'AU': GradeCode.au,
  'GA': GradeCode.ga,
  'TGA': GradeCode.tga,
  'I': GradeCode.incomplete,
  'RRA': GradeCode.rra,
};

final _letters = {
  for (final e in gradeValues.entries) e.value: e.key,
  GradeCode.dash: '–',
};

/// Stored value → letter. Unknown values show as "?".
String gradecalc(int s) => _letters[s] ?? '?';

/// Letter → stored value. An empty string means cleared.
int reversegradecalc(String s) =>
    s == '' ? GradeCode.clr : gradeValues[s] ?? GradeCode.unknown;

/// The official grades few courses give (project, thesis and audit grades), in
/// their official words: every picker's "More grades", in this order.
const rareGrades = [
  'Excellent',
  'Outstanding',
  'Very Good',
  'Good',
  'Above Average',
  'Average',
  'Below Average',
  'Fair',
  'Poor',
  'Acceptable',
  'Unacceptable',
  'S',
  'U',
  'Continuing',
  'AU',
  'GA',
  'TGA',
  'I',
  'RRA',
];

/// Order of the grade picker. "" is how a cleared grade is picked.
const pickerGrades = [
  'A',
  'A-',
  'B',
  'B-',
  'C',
  'C-',
  'D',
  'E',
  'NC',
  'RC',
  'W',
  'CLR',
  'GD',
  'ONG',
  ...rareGrades,
  '',
];

const _short = <int, String>{
  GradeCode.excellent: 'Ex',
  GradeCode.outstanding: 'Out',
  GradeCode.veryGood: 'VG',
  GradeCode.good: 'Good',
  GradeCode.aboveAverage: 'AA',
  GradeCode.average: 'Avg',
  GradeCode.belowAverage: 'BA',
  GradeCode.fair: 'Fair',
  GradeCode.poor: 'Poor',
  GradeCode.acceptable: 'Acc',
  GradeCode.unacceptable: 'Unac',
  GradeCode.continuing: 'Cont',
};

/// [s] in at most four letters, for a chip in a row (owner, 2026-12-31): "Avg"
/// for Average. The grades that are short already are as they are.
String gradeShort(int s) => _short[s] ?? gradecalc(s);

const _words = <int, String>{
  GradeCode.satisfactory: 'Satisfactory',
  GradeCode.unsatisfactory: 'Unsatisfactory',
  GradeCode.au: 'Audit',
  GradeCode.ga: 'Grade Awaited',
  GradeCode.tga: 'Thesis Grade Awaited',
  GradeCode.incomplete: 'Incomplete',
  GradeCode.rra: 'Required to Register Again',
  GradeCode.ongoing: 'Ongoing',
};

/// [s] in words, for screen readers: "Ongoing" rather than "ONG".
String gradeWords(int s) => _words[s] ?? gradecalc(s);
