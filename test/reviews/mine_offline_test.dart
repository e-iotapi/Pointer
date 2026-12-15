// Your reviews, opened offline with nothing saved: the header and tabs stay.
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/platform/online_stub.dart' as net;
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/no_connection.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Down implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
}

void main() {
  setUpAll(() async {
    Hive.init((await Directory.systemTemp.createTemp('mine_off')).path);
    await openSharedCache();
    await Hive.openBox('settingsBox');
  });
  tearDown(() {
    roleStore = null;
    net.stubOnline = true;
  });

  testWidgets('offline Your reviews keeps the header and tabs', (t) async {
    await t.runAsync(() => rememberReview('HSS F101'));
    myUid = 'u-me';
    roleStore = RoleStore(
      _Down(),
      me: 'f20230456@goa.bits-pilani.ac.in',
      myName: 'Student',
    );
    net.stubOnline = false;
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: const ReviewsHome(yours: true),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.byType(NoConnection), findsOneWidget);
    expect(find.text('Course reviews'), findsOneWidget);
    expect(find.textContaining('Your reviews'), findsOneWidget);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
  });
}
