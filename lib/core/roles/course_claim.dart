import 'package:cloud_firestore/cloud_firestore.dart';

/// `courseClaims/<campus>|<course>` (B2): a department took over a GEN-prefix
/// course; [at] is epoch ms.
class CourseClaim {
  const CourseClaim({
    required this.campus,
    required this.courseId,
    required this.dept,
    required this.byName,
    required this.byEmail,
    required this.at,
  });

  final String campus, courseId, dept, byName, byEmail;
  final int at;

  static int ms(Object? v) => switch (v) {
    Timestamp t => t.millisecondsSinceEpoch,
    num n => n.toInt(),
    _ => 0,
  };

  factory CourseClaim.fromMap(Map m) {
    final by = (m['by'] as Map?) ?? const {};
    return CourseClaim(
      campus: '${m['campus']}',
      courseId: '${m['courseId']}',
      dept: '${m['dept']}',
      byName: '${by['name'] ?? ''}',
      byEmail: '${by['email'] ?? ''}',
      at: ms(m['at']),
    );
  }

  Map<String, dynamic> toMap() => {
    'campus': campus,
    'courseId': courseId,
    'dept': dept,
    'by': {'email': byEmail, 'name': byName},
    'at': at,
  };
}
