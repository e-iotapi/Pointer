// Characterization of the data helpers split out of dept_resources.dart.
import 'package:cgpa_calculator/admin/dept_resources_data.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:flutter_test/flutter_test.dart';

Resource _r(String id, List<String> courses, {bool removed = false}) =>
    Resource(
      id: id,
      title: 'T$id',
      url: 'https://example.com/$id',
      campus: 'goa',
      department: 'CS',
      courseIds: courses,
      removed: removed,
    );

void main() {
  test('the saved copy reads back the same links and reports', () {
    final data = (
      links: [
        _r('a', ['CS F111']),
      ],
      flags: [
        const ResourceFlag(
          resourceId: 'a',
          campus: 'goa',
          department: 'CS',
          courseIds: ['CS F111'],
          count: 2,
          reasons: {'broken': 2},
        ),
      ],
    );
    final back = decodeResourcesData(encodeResourcesData(data));
    expect(
      [for (final r in back.links) r.toMap()],
      [for (final r in data.links) r.toMap()],
    );
    expect(back.flags.single.resourceId, 'a');
    expect(back.flags.single.toMap(), data.flags.single.toMap());
  });

  test('linksByCourse groups live links per course, removed ones dropped', () {
    final a = _r('a', ['CS F111', 'CS F211']);
    final b = _r('b', ['CS F111']);
    final gone = _r('c', ['CS F111'], removed: true);
    final by = linksByCourse([a, b, gone]);
    expect(by.keys, unorderedEquals(['CS F111', 'CS F211']));
    expect(by['CS F111'], [a, b]);
    expect(by['CS F211'], [a]);
    expect(linksByCourse(const []), isEmpty);
  });
}
