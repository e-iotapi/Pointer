// Shared by the load-on-open cards: a Firestore whose reads never finish
// (loading) or always fail (offline), and the three screens, rendered with
// nothing saved on the device.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cgpa_calculator/core/cache/cache_first.dart'
    show sharedCacheBox;
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/more/representatives_page.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/features/reviews/professor_reviews.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';

/// Every read waits forever.
class HangDb implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
    #doc => HangDoc(),
    #collection || #collectionGroup => HangCol(),
    _ => throw UnimplementedError('${i.memberName}'),
  };
}

// ignore: subtype_of_sealed_class
class HangDoc implements DocumentReference<Map<String, dynamic>> {
  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
    #get => Completer<Never>().future,
    #collection => HangCol(),
    _ => this,
  };
}

// ignore: subtype_of_sealed_class
class HangCol implements CollectionReference<Map<String, dynamic>> {
  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
    #get => Completer<Never>().future,
    #doc => HangDoc(),
    _ => this,
  };
}

/// Every read fails as if the device had no connection.
class DownDb implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
}

/// Nothing saved: what a student who never opened the screen has.
Future<void> clearSaved() async => sharedCacheBox?.clear();

typedef Card = (String, Widget Function(FirebaseFirestore), double);

final cards = <Card>[
  ('s_reviews_home', (_) => const ReviewsHome(), 844),
  ('s_course_reviews', (_) => const CourseReviewsPage(courseId: takingId), 880),
  ('s_prof_reviews', (_) => const ProfessorReviewsPage(professorId: 'p1'), 844),
  ('m_representatives', (_) => const RepresentativesPage(), 844),
];

/// [screen] as the student, over [db], with nothing saved.
Widget Function() over(
  FirebaseFirestore db,
  Widget Function(FirebaseFirestore) screen,
) => () {
  roleStore = RoleStore(db, me: studentEmail, myName: 'Student');
  return screen(db);
};

/// With SHOTS_2X set: also writes this frame at 2x (780 px wide at 390),
/// `<name>_<light|dark>_<width>.png`, for the owner to look at.
Future<void> Function(WidgetTester) shot2x(String name) => (t) async {
  final dir = Platform.environment['SHOTS_2X'];
  if (dir == null) return;
  final scale =
      MediaQuery.of(t.element(find.byType(Navigator).first)).textScaler;
  if (scale != TextScaler.noScaling) return;
  final dark =
      Theme.of(t.element(find.byType(Navigator).first)).brightness ==
      Brightness.dark;
  final width = (t.view.physicalSize.width / 2).round();
  final box =
      t.renderObject(find.byType(RepaintBoundary).first)
          as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await box.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(
      '$dir/${name}_${dark ? 'dark' : 'light'}_$width.png',
    ).writeAsBytesSync(png!.buffer.asUint8List());
  });
};
