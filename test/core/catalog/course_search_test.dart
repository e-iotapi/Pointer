// matchesCourseQuery: the one row test every course search box uses.
import 'package:cgpa_calculator/core/catalog/course_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool m(
    String q, {
    String code = 'CS F372',
    String title = '',
    List<String> profs = const [],
  }) => matchesCourseQuery(q, code: code, title: title, professors: profs);

  test('a blank query matches everything', () {
    expect(m(''), isTrue);
    expect(m('   '), isTrue);
  });

  test('code, case- and space-insensitive', () {
    expect(m('CS F372'), isTrue);
    expect(m('cs f372'), isTrue);
    expect(m('csf372'), isTrue);
    expect(m('CSF 372'), isTrue);
    expect(m('f37'), isTrue);
    expect(m('EEE F211'), isFalse);
  });

  test('course name, whole or by word', () {
    expect(m('operating', title: 'Operating Systems'), isTrue);
    expect(m('OPERATING SYSTEMS', title: 'Operating Systems'), isTrue);
    expect(m('operatingsystems', title: 'Operating Systems'), isTrue);
    expect(m('oper sys', title: 'Operating Systems'), isTrue);
    expect(m('compilers', title: 'Operating Systems'), isFalse);
  });

  test('any professor', () {
    final profs = ['Ramesh Menon', 'A. Iyer'];
    expect(m('menon', profs: profs), isTrue);
    expect(m('iyer', profs: profs), isTrue);
    expect(m('ramesh menon', profs: profs), isTrue);
    expect(m('bhat', profs: profs), isFalse);
  });

  test('synonyms and campus jargon widen the query', () {
    expect(m('os', title: 'Operating Systems'), isTrue);
    expect(
      m('dsa', code: 'CS F211', title: 'Data Structures and Algorithms'),
      isTrue,
    );
    expect(m('ml', code: 'BITS F464', title: 'Machine Learning'), isTrue);
    expect(m('dsa', title: 'Operating Systems'), isFalse);
  });
}
