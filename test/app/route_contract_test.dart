// Every route path of the app router, joined with its parents, against the
// checked-in list, so a refactor cannot drop a route silently. Intended
// change: run with ROUTE_CONTRACT_WRITE=1 and commit the new file.
import 'dart:io';

import 'package:cgpa_calculator/app/router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void _walk(List<RouteBase> routes, String parent, List<String> out) {
  for (final r in routes) {
    var here = parent;
    if (r is GoRoute) {
      here =
          r.path.startsWith('/')
              ? r.path
              : '${parent == '/' ? '' : parent}/${r.path}';
      out.add(here);
    }
    _walk(r.routes, here, out);
  }
}

void main() {
  test('the router keeps every route in route_contract.txt', () {
    final paths = <String>[];
    _walk(appRoutes, '', paths);
    paths.sort();
    final file = File('test/app/route_contract.txt');
    if (Platform.environment['ROUTE_CONTRACT_WRITE'] == '1') {
      file.writeAsStringSync('${paths.join('\n')}\n');
    }
    expect(paths, file.readAsLinesSync());
  });
}
