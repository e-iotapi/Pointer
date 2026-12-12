import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/contacts.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/features/resources/resource_course_controller.dart';
import 'package:cgpa_calculator/features/resources/resources_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Resource link(String id, String title) => Resource(
  id: id,
  title: title,
  url: 'https://x.org/$id',
  campus: 'goa',
  department: 'EEE',
);

void main() {
  group('ResourcesController', () {
    test(
      'the first keystroke reads the links once, then searches them',
      () async {
        var reads = 0;
        final c = ResourcesController(
          peek: (_) => null,
          load: (_) {
            reads++;
            return Future.value([link('a', 'Signals notes')]);
          },
        );
        var redraws = 0;
        c.addListener(() => redraws++);
        c.search.text = ' signals ';
        expect(c.q, 'signals');
        expect(c.links, isNull);
        c.typed('goa');
        await Future<void>.delayed(Duration.zero);
        expect(c.links, hasLength(1));
        expect(c.results().map((r) => r.id), ['a']);
        c.typed('goa');
        expect(reads, 1);
        expect(redraws, 3);
        c.dispose();
      },
    );

    test('saved links are used without a read', () {
      var reads = 0;
      final c = ResourcesController(
        peek: (_) => [link('a', 'Notes')],
        load: (_) {
          reads++;
          return null;
        },
      );
      c.typed('goa');
      expect(c.links, hasLength(1));
      expect(reads, 0);
      c.dispose();
    });

    test(
      'a failed read leaves the links unset; clear empties the box',
      () async {
        final c = ResourcesController(
          peek: (_) => null,
          load: (_) => Future.error(StateError('offline')),
        );
        c.search.text = 'x';
        c.typed('goa');
        await Future<void>.delayed(Duration.zero);
        expect(c.links, isNull);
        c.clear();
        expect(c.q, '');
        c.dispose();
      },
    );
  });

  group('course board', () {
    DirectoryEntry person(
      String name,
      List<ListedRole> roles, {
      String? email,
      String? whatsapp,
      String? phone,
    }) => DirectoryEntry(
      email: '$name@x',
      name: name,
      campus: 'goa',
      roles: roles,
      shownEmail: email,
      whatsapp: whatsapp,
      phone: phone,
    );
    ListedRole cr(String course, DateTime until) => (
      role: GrantRole.course,
      scope: course,
      programme: null,
      until: until,
      secretary: false,
    );

    test('the CR is the first person with a live grant for that course', () {
      final live = DateTime.now().add(const Duration(days: 5));
      final lapsed = DateTime.now().subtract(const Duration(days: 1));
      final people = [
        person('old', [cr('EEE F111', lapsed)]),
        person('other', [cr('EEE F112', live)]),
        person('right', [cr('EEE F111', live)]),
      ];
      expect(crOf(people, 'EEE F111')?.name, 'right');
      expect(crOf(people, 'CS F111'), isNull);
    });

    test('contact pills: only what was shared, digits only for WhatsApp', () {
      expect(contactPills(person('a', const [])), isEmpty);
      final pills = contactPills(
        person(
          'a',
          const [],
          email: 'a@b.c',
          whatsapp: '+91 98765-43210',
          phone: '+91 98 76',
        ),
      );
      expect(pills, [
        ('Email', 'mailto:a@b.c'),
        ('WhatsApp', 'https://wa.me/919876543210'),
        ('Call', 'tel:+919876'),
      ]);
    });

    test('reload bumps the key and tells the page', () {
      final c = ResourceCourseController('EEE F111');
      var n = 0;
      c.addListener(() => n++);
      c.reload();
      expect([c.loads, n], [1, 1]);
      expect(c.dept, 'ELEC');
      c.dispose();
    });
  });
}
