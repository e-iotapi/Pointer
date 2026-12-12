import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/features/contribute/add_controller.dart';
import 'package:cgpa_calculator/features/contribute/contribute_controller.dart';
import 'package:cgpa_calculator/features/contribute/edit_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Resource link({bool approved = true, bool removed = false, String why = ''}) =>
    Resource(
      id: 'a',
      title: 'Notes',
      url: 'https://x.org/a',
      campus: 'goa',
      department: 'EEE',
      approved: approved,
      removed: removed,
      rejectedReason: why,
      publishedAt: DateTime.now().millisecondsSinceEpoch,
    );

void main() {
  group('ContributeController', () {
    final all = [
      link(),
      link(approved: false),
      link(removed: true, why: 'broken'),
      link(removed: true),
    ];
    final now = DateTime.now();

    test(
      'the filter picks which states show; a removed link without a reason never shows',
      () {
        final c = ContributeController();
        expect(c.rows(all, now, direct: false), hasLength(3));
        c.select(ContribFilter.awaiting);
        expect(c.rows(all, now, direct: false).map((e) => e.$2), [
          LinkState.awaiting,
        ]);
        c.select(ContribFilter.rejected);
        expect(c.rows(all, now, direct: false).map((e) => e.$2), [
          LinkState.rejected,
        ]);
        c.dispose();
      },
    );

    test(
      'staff see every link whatever the filter; first-link state and empty text',
      () {
        final c = ContributeController()..select(ContribFilter.approved);
        expect(c.rows(all, now, direct: true), hasLength(3));
        expect(c.isFirst(const [], direct: false), isTrue);
        expect(c.isFirst(const [], direct: true), isFalse);
        expect(c.emptyText(const [], direct: false), 'No links yet');
        expect(c.emptyText(all, direct: false), 'No approved links.');
        expect(c.emptyText(all, direct: true), 'No links yet');
        c.dispose();
      },
    );
  });

  group('EditController', () {
    test(
      'fills once, refuses an empty name or a bad address, saves a good one',
      () async {
        Resource? saved;
        final c = EditController(update: (r) async => saved = r);
        c.fill(link());
        c.title.text = 'changed';
        c.fill(link());
        expect(c.title.text, 'changed');
        c.title.text = ' ';
        c.url.text = 'not a link';
        expect(await c.save(link()), isFalse);
        expect(
          [c.titleError, c.urlError],
          ['Give the link a name.', 'Paste a full web address.'],
        );
        c.title.text = ' New ';
        c.url.text = 'https://y.org/z';
        expect(await c.save(link()), isTrue);
        expect([saved?.title, saved?.url], ['New', 'https://y.org/z']);
        c.dispose();
      },
    );

    test('a failed save says why and frees the button', () async {
      final c = EditController(update: (_) => Future.error(StateError('no')));
      c.title.text = 'a';
      c.url.text = 'https://y.org';
      expect(await c.save(link()), isFalse);
      expect(c.busy, isFalse);
      expect(c.error, isNotEmpty);
      c.dispose();
    });
  });

  group('AddController', () {
    AddController make(List<Resource> sent, {bool direct = false}) =>
        AddController(
          stores: AddStores(
            direct: direct,
            add: (l, _) async => sent.add(l),
            addBatch: (l) async => sent.addAll(l),
          ),
        );

    test(
      'a batch needs a place and valid rows; blank extra rows are skipped',
      () async {
        final sent = <Resource>[];
        final c = make(sent)..addRow();
        c.rows[0].name.text = 'Notes';
        c.rows[0].url.text = 'https://x.org/n';
        expect(await c.publish('goa'), isNull);
        expect(c.error, 'Choose where these links belong.');
        c.pickDept('EEE');
        expect(
          await c.publish('goa'),
          'Sent for approval. Your links are live now.',
        );
        expect(sent.map((r) => r.title), ['Notes']);
        expect(sent.single.scope, 'department');
        c.dispose();
      },
    );

    test('row errors stop the save; staff get the published message', () async {
      final sent = <Resource>[];
      final c = make(sent, direct: true);
      c.pickDept('EEE');
      c.rows[0].url.text = 'nope';
      expect(await c.publish('goa'), isNull);
      expect(c.rows[0].nameError, isNotNull);
      expect(sent, isEmpty);
      c.rows[0].name.text = 'A';
      c.rows[0].url.text = 'https://x.org';
      expect(await c.publish('goa'), 'Link published');
      expect(c.count, 1);
      c.dispose();
    });

    test(
      'a picked course sets the department; changing it drops a course from another',
      () {
        final c = make([])..setCourse(true);
        c.pickCourse('EEE F111');
        expect(c.dept, 'ELEC');
        c.pickDept('CS');
        expect(c.courseId, isNull);
        c.dispose();
      },
    );
  });
}
