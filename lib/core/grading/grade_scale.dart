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

  /// Registered for the course again (RC).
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

  /// AC: no grade points.
  static const ac = -23;

  /// AU: no grade points.
  static const au = -24;

  /// DP: no grade points.
  static const dp = -25;

  /// EL: no grade points.
  static const el = -26;

  /// DEL: no grade points.
  static const del = -27;

  /// HEL: no grade points.
  static const hel = -28;

  /// GA: no grade points.
  static const ga = -29;

  /// TGA: no grade points.
  static const tga = -30;

  /// I: no grade points.
  static const incomplete = -31;

  /// NA: no grade points.
  static const na = -32;

  /// RRA: no grade points.
  static const rra = -33;

  /// XR: no grade points.
  static const xr = -34;

  /// What [reversegradecalc] returns for an unknown letter.
  static const unknown = -100;
}

/// Codes that count in the credits shown, like GD, and nowhere else: no
/// points, no denominator. Pending the owner's confirmation of the list.
const creditGrades = <int>{
  GradeCode.excellent,
  GradeCode.outstanding,
  GradeCode.veryGood,
  GradeCode.good,
  GradeCode.aboveAverage,
  GradeCode.average,
  GradeCode.belowAverage,
  GradeCode.fair,
  GradeCode.poor,
  GradeCode.acceptable,
  GradeCode.satisfactory,
};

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
  'AC': GradeCode.ac,
  'AU': GradeCode.au,
  'DP': GradeCode.dp,
  'EL': GradeCode.el,
  'DEL': GradeCode.del,
  'HEL': GradeCode.hel,
  'GA': GradeCode.ga,
  'TGA': GradeCode.tga,
  'I': GradeCode.incomplete,
  'NA': GradeCode.na,
  'RRA': GradeCode.rra,
  'XR': GradeCode.xr,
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
  'AC',
  'AU',
  'DP',
  'EL',
  'DEL',
  'HEL',
  'GA',
  'TGA',
  'I',
  'NA',
  'RRA',
  'XR',
  '',
];

const _words = <int, String>{
  GradeCode.satisfactory: 'Satisfactory',
  GradeCode.unsatisfactory: 'Unsatisfactory',
  GradeCode.ac: 'Allowed to Continue',
  GradeCode.au: 'Audit',
  GradeCode.dp: 'Discontinued from the Programme',
  GradeCode.el: 'Elective',
  GradeCode.del: 'Discipline Elective',
  GradeCode.hel: 'Humanities Elective',
  GradeCode.ga: 'Grade Awaited',
  GradeCode.tga: 'Thesis Grade Awaited',
  GradeCode.incomplete: 'Incomplete',
  GradeCode.na: 'Not Applicable',
  GradeCode.rra: 'Required to Register Again',
  GradeCode.xr: "Previous grade 'X' repeated",
  GradeCode.ongoing: 'Ongoing',
};

/// [s] in words, for screen readers: "Ongoing" rather than "ONG".
String gradeWords(int s) => _words[s] ?? gradecalc(s);
