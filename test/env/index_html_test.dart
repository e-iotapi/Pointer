import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cgpa_calculator/firebase_options.dart';
import 'package:cgpa_calculator/firebase_options_staging.dart';

/// firebase_core_web's `supportedFirebaseJsSdkVersion`, read from its source:
/// the package is web-only, so a VM test can't import it.
String firebaseSdkVersion() {
  final config =
      jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
          as Map;
  final pkg = (config['packages'] as List).cast<Map>().firstWhere(
    (p) => p['name'] == 'firebase_core_web',
  );
  final root = Uri.parse('${pkg['rootUri']}/').resolve('lib/src/');
  final dir =
      root.isAbsolute
          ? root
          : Directory('.dart_tool').absolute.uri.resolveUri(root);
  final src =
      File.fromUri(dir.resolve('firebase_sdk_version.dart')).readAsStringSync();
  return RegExp(
    r"supportedFirebaseJsSdkVersion = '([\d.]+)'",
  ).firstMatch(src)!.group(1)!;
}

// web/index.html preloads the Firebase JS SDK that FlutterFire imports at
// startup. A preload of another version is a second, wasted download, so a
// firebase_core_web upgrade must update the links too.
void main() {
  test('index.html preloads the Firebase SDK version FlutterFire loads', () {
    final html = File('web/index.html').readAsStringSync();
    final versions =
        RegExp(
          r'gstatic\.com/firebasejs/([\d.]+)/',
        ).allMatches(html).map((m) => m.group(1)).toSet();
    expect(versions, {firebaseSdkVersion()});
  });

  test('analytics loads after the first frame, not with the page', () {
    final html = File('web/index.html').readAsStringSync();
    expect(
      html,
      isNot(contains('<script async src="https://www.googletagmanager')),
    );
    expect(html, contains("addEventListener('flutter-first-frame', loadGtag)"));
  });

  // The engine waits for every font before main(); index.html starts them
  // with the page. A font added to pubspec without its preload loads late.
  test('index.html preloads exactly the bundled fonts', () {
    final html = File('web/index.html').readAsStringSync();
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final bundled = {
      for (final m in RegExp(r'asset: (fonts/\S+)').allMatches(pubspec))
        'assets/${m.group(1)}',
      'assets/fonts/MaterialIcons-Regular.otf',
    };
    final preloaded = {
      for (final m in RegExp(
        r'rel="preload" as="fetch" crossorigin href="(assets/fonts/[^"]+)"',
      ).allMatches(html))
        m.group(1)!,
    };
    expect(preloaded, bundled);
  });

  // web/flutter_bootstrap.js replaces Flutter's default loader call. It
  // skips the service worker: Flutter's is a self-unregistering stub now,
  // and the loader would await it before fetching the engine.
  test('the bootstrap template loads without the service worker', () {
    final js = File('web/flutter_bootstrap.js').readAsStringSync();
    expect(js, contains('{{flutter_js}}'));
    expect(js, contains('{{flutter_build_config}}'));
    expect(js, isNot(contains('serviceWorkerSettings:')));
  });

  // index.html starts Firebase itself and FlutterFire reuses that app. If its
  // options differ from the Dart ones, FlutterFire throws duplicate-app and
  // the app never starts.
  test('index.html starts Firebase with the options Dart uses', () {
    final html = File('web/index.html').readAsStringSync();
    Map<String, String> block(String name) => {
      for (final m in RegExp(
        r"(\w+): '([^']*)'",
      ).allMatches(RegExp('const $name = \\{([^}]*)\\}').firstMatch(html)!.group(1)!))
        m.group(1)!: m.group(2)!,
    };
    Map<String, Object?> dart(Map<String, dynamic> m) =>
        {...m}..removeWhere((_, v) => v == null);
    expect(block('STAGING'), dart(StagingFirebaseOptions.web.asMap));
    expect(block('PROD'), dart(DefaultFirebaseOptions.web.asMap));
    final core = html.indexOf('window.firebase_core =');
    expect(core, greaterThan(html.indexOf('window.firebase_auth =')));
    expect(core, greaterThan(html.indexOf('window.firebase_firestore =')));
  });

  // The offline worker (web/pointer_sw.js) is registered only from a manifest
  // that exists and is not switched off; "off" is the kill switch.
  test('index.html registers the offline worker from the manifest, with a kill switch', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains("fetch('pointer_manifest.json'"));
    expect(html, contains('m.off'));
    expect(html, contains('g.unregister()'));
    // /calculator/ and /beta/ share an origin: only this scope's worker and caches.
    expect(html, contains('new URL(g.scope).pathname === scope'));
    expect(html, contains("'pointer-' + scope + '-'"));
    expect(html, contains('setTimeout(run, 15000)'));
    expect(html, contains("register('pointer_sw.js')"));
    expect(html, contains("addEventListener('flutter-first-frame'"));
    final sw = File('web/pointer_sw.js').readAsStringSync();
    expect(sw, isNot(contains('skipWaiting')));
    expect(sw, isNot(contains('clients.claim')));
  });

  test('index.html starts with the channel loader, before the base href', () {
    final html = File('web/index.html').readAsStringSync();
    final a = html.indexOf('<!-- channel-loader -->');
    expect(a, greaterThan(0));
    expect(a, lessThan(html.indexOf('<base ')));
    expect(html, contains('<!-- /channel-loader -->'));
  });
}
