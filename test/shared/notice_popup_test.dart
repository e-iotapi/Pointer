import 'package:cgpa_calculator/app/notice_host.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/notice_popup.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  theme: AppPalette.light.materialTheme,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('NoticePopup renders kind badge, title, body, and safe buttons',
      (t) async {
    NoticeButton? tapped;
    var dismissed = false;
    await t.pumpWidget(
      _app(
        NoticePopup.fromItem(
          const NoticeItem(
            id: 'n1',
            title: 'Timetable updated',
            body: 'Check your updated room numbers.',
            kind: NoticeKind.update,
            buttons: [
              NoticeButton(label: 'Bad', url: 'http://insecure.example'),
              NoticeButton(label: 'Open', route: '/calendar'),
            ],
          ),
          onAction: (b) => tapped = b,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    expect(find.text('Timetable updated'), findsOneWidget);
    expect(find.text('Check your updated room numbers.'), findsOneWidget);
    expect(find.byType(TagBadge), findsOneWidget);
    expect(find.text('UPDATE'), findsOneWidget);
    expect(find.text('Bad'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);

    await t.tap(find.text('Open'));
    expect(tapped?.route, '/calendar');

    await t.tap(find.text('Dismiss'));
    expect(dismissed, isTrue);
  });

  testWidgets('showNoticePopup barrier tap dismisses as null', (t) async {
    NoticeButton? result = const NoticeButton(label: 'sentinel', route: '/');
    await t.pumpWidget(
      _app(
        Builder(
          builder:
              (ctx) => TextButton(
                onPressed: () async {
                  result = await showNoticePopup(
                    ctx,
                    notice: const NoticeItem(
                      id: 'n2',
                      title: 'Alert',
                      body: 'Server pause',
                      kind: NoticeKind.alert,
                    ),
                  );
                },
                child: const Text('Show'),
              ),
        ),
      ),
    );
    await t.tap(find.text('Show'));
    await t.pumpAndSettle();
    expect(find.text('Alert'), findsOneWidget);

    // Tap the barrier outside the dialog.
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('Alert'), findsNothing);
    expect(result, isNull);
  });

  testWidgets('NoticeHost waits delay, shows max 3 sequentially, routes and marks seen',
      (t) async {
    final seen = <String>[];
    final routes = <String>[];
    final urls = <String>[];
    final items = [
      const NoticeItem(
        id: 'n1',
        title: 'One',
        body: 'First',
        kind: NoticeKind.request,
        fromInbox: true,
        buttons: [NoticeButton(label: 'Go', route: '/more/contribute')],
      ),
      const NoticeItem(
        id: 'n2',
        title: 'Two',
        body: 'Second',
        kind: NoticeKind.news,
        buttons: [
          NoticeButton(label: 'Docs', url: 'https://example.com/docs'),
        ],
      ),
      const NoticeItem(id: 'n3', title: 'Three', body: 'Third'),
      const NoticeItem(id: 'n4', title: 'Four', body: 'Should not show'),
    ];
    final navKey = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        theme: AppPalette.light.materialTheme,
        builder:
            (_, child) => NoticeHost(
              navigatorKey: navKey,
              delay: const Duration(milliseconds: 200),
              loadNotices: () async => items,
              onDismiss: (id) async => seen.add(id),
              onRoute: routes.add,
              onUrl: urls.add,
              child: child!,
            ),
        home: const Scaffold(body: Text('Home')),
      ),
    );
    // Not shown before delay.
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('One'), findsNothing);

    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();

    expect(find.text('Two'), findsOneWidget);
    await t.tap(find.text('Docs'));
    await t.pumpAndSettle();

    expect(find.text('Three'), findsOneWidget);
    await t.tapAt(const Offset(10, 10)); // barrier tap = Dismiss
    await t.pumpAndSettle();

    expect(find.text('Four'), findsNothing);
    expect(seen, ['n1', 'n2', 'n3']);
    expect(routes, ['/more/contribute']);
    expect(urls, ['https://example.com/docs']);
  });

  group('SYNC-01 conflict snack bar', () {
    tearDown(() => Sync.hasConflictBackup.value = false);

    Widget host() => MaterialApp(
      theme: AppPalette.light.materialTheme,
      builder: (_, child) => NoticeHost(enabled: false, child: child!),
      home: const Scaffold(body: Text('Home')),
    );

    testWidgets('a conflict says so and offers Restore mine', (t) async {
      await t.pumpWidget(host());
      await t.pump();
      expect(find.byType(SnackBar), findsNothing);
      Sync.hasConflictBackup.value = true;
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      expect(
        find.text(
          'Newer changes synced from another device. Your offline edits '
          'were backed up.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(SnackBarAction, 'Restore mine'), findsOneWidget);
    });

    testWidgets('a backup left from before shows on the first frame', (t) async {
      Sync.hasConflictBackup.value = true;
      await t.pumpWidget(host());
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      expect(find.text('Restore mine'), findsOneWidget);
    });
  });
}
