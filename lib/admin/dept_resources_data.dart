import 'package:cgpa_calculator/core/resources/resource.dart';

/// What Department and Course Resources load: the links and open reports.
typedef ResourcesData = ({List<Resource> links, List<ResourceFlag> flags});

/// The saved copy's shape (`remembered` / `peekCache`).
Map<String, dynamic> encodeResourcesData(ResourcesData d) => {
  'links': [for (final r in d.links) r.toMap()],
  'flags': [
    for (final f in d.flags) {'id': f.resourceId, ...f.toMap()},
  ],
};

ResourcesData decodeResourcesData(Object? o) {
  final m = o as Map;
  return (
    links: [for (final r in m['links'] as List) Resource.fromMap(r as Map)],
    flags: [
      for (final f in m['flags'] as List)
        ResourceFlag.fromMap('${(f as Map)['id']}', f),
    ],
  );
}

/// The By course tab: each course's live links, in the order listed.
Map<String, List<Resource>> linksByCourse(List<Resource> links) {
  final byCourse = <String, List<Resource>>{};
  for (final r in links.where((r) => !r.removed)) {
    for (final c in r.courseIds) {
      (byCourse[c] ??= []).add(r);
    }
  }
  return byCourse;
}
