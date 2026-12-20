import 'package:cgpa_calculator/core/resources/resource_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';

/// The signed-in user's resource store, or `null` before sign-in.
ResourceStore? get resourceStore => switch (roleStore) {
  final r? => ResourceStore(r, uid: myUid),
  null => null,
};

/// The programme codes in [discipline] ("B3A7" → B3, A7; "--" is none).
List<String> programmesOf(String discipline) => [
  for (var i = 0; i + 2 <= discipline.length; i += 2)
    if (discipline.substring(i, i + 2) != '--') discipline.substring(i, i + 2),
];
