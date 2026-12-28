import 'package:cgpa_calculator/app/app_boot.dart';
import 'package:cgpa_calculator/auth_util.dart';
import 'package:cgpa_calculator/core/env/app_env.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/features/auth/sign_in_helpers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

const _staging = FirebaseOptions(
  apiKey: 'k',
  appId: 'staging-app',
  messagingSenderId: 's',
  projectId: 'staging-project',
);
const _prod = FirebaseOptions(
  apiKey: 'k',
  appId: 'prod-app',
  messagingSenderId: 's',
  projectId: 'prod-project',
);

String _refuse(String? email, bool? allowed) =>
    authRefusalMessage(null, allowed, email: email, isBits: isBitsEmail);

void main() {
  group('selectFirebaseOptions', () {
    FirebaseOptions pick(AppEnv env, [String? id]) => selectFirebaseOptions(
      env: env,
      staging: _staging,
      prod: _prod,
      emulatorProjectId: id,
    );

    test('staging takes the staging project', () {
      expect(pick(AppEnv.staging, 'ignored'), _staging);
    });
    test('emulator takes the prod options under the given project id', () {
      final o = pick(AppEnv.emulator, 'demo-worker-3');
      expect(o.projectId, 'demo-worker-3');
      expect(o.appId, _prod.appId);
    });
    test('emulator defaults to demo-pointer', () {
      expect(pick(AppEnv.emulator).projectId, 'demo-pointer');
    });
    test('prod takes the prod project', () {
      expect(pick(AppEnv.prod, 'ignored'), _prod);
    });
  });

  group('boot path guard', () {
    const guarded = [
      '/calculator/admin',
      '/calculator/admin/notices',
      '/calculator/maintain',
      '/calculator/roles',
      '/calculator/campus',
    ];
    const open = [
      '/calculator/stats',
      '/calculator/',
      '/calculator/administer',
    ];

    test('matches the guarded routes only', () {
      for (final p in guarded) {
        expect(isGuardedBootPath(p), isTrue, reason: p);
      }
      for (final p in open) {
        expect(isGuardedBootPath(p), isFalse, reason: p);
      }
    });
    test('waits for roles on a guarded path unless already privileged', () {
      for (final p in guarded) {
        expect(
          shouldWaitForRolesBeforeApp(path: p, privileged: false),
          isTrue,
          reason: p,
        );
        expect(
          shouldWaitForRolesBeforeApp(path: p, privileged: true),
          isFalse,
          reason: p,
        );
      }
      for (final p in open) {
        expect(
          shouldWaitForRolesBeforeApp(path: p, privileged: false),
          isFalse,
          reason: p,
        );
      }
    });
  });

  group('authRefusalMessage', () {
    test('removed campus', () {
      expect(
        _refuse('f20204153@dubai.bits-pilani.ac.in', false),
        'Pointer is for the Goa, Hyderabad and Pilani campuses.',
      );
    });
    test('BITS faculty and staff', () {
      expect(
        _refuse('testfaculty@goa.bits-pilani.ac.in', false),
        "Pointer is for BITS students. Faculty and staff accounts can't use it.",
      );
    });
    test('unknown (offline)', () {
      expect(
        _refuse('x@gmail.com', null),
        'Could not check x@gmail.com. Check your connection and try again.',
      );
    });
    test('non-BITS email', () {
      expect(
        _refuse('x@gmail.com', false),
        'Sign in with your BITS email. x@gmail.com is not a BITS Pilani campus account.',
      );
    });
    test('no email', () {
      expect(
        _refuse(null, false),
        'Sign in with your BITS email. that account is not a BITS Pilani campus account.',
      );
      expect(
        _refuse(null, null),
        'Could not check that account. Check your connection and try again.',
      );
    });
  });

  group('formatSignInError', () {
    test('a String passes through', () {
      expect(formatSignInError('refused'), 'refused');
    });
    test('popup closed by the user', () {
      expect(
        formatSignInError(FirebaseAuthException(code: 'popup-closed-by-user')),
        'The sign-in window closed before it finished. Tap Sign in again: '
        'this time it opens Google in this tab.',
      );
    });
    test('other FirebaseAuthException: message, else code', () {
      expect(
        formatSignInError(FirebaseAuthException(code: 'x', message: 'Boom')),
        'Sign-in failed: Boom',
      );
      expect(
        formatSignInError(FirebaseAuthException(code: 'no-user')),
        'Sign-in failed: no-user',
      );
    });
    test('any other error', () {
      expect(
        formatSignInError(StateError('bad')),
        'Sign-in failed: Bad state: bad',
      );
    });
  });

  test('deviceSignsInByRedirect: every device but a computer', () {
    for (final d in InstallDevice.values) {
      expect(
        deviceSignsInByRedirect(d),
        d != InstallDevice.desktop,
        reason: '$d',
      );
    }
    expect(deviceSignsInByRedirect(InstallDevice.ios), isTrue);
    expect(deviceSignsInByRedirect(InstallDevice.android), isTrue);
    expect(deviceSignsInByRedirect(InstallDevice.desktop), isFalse);
  });

  test('live hub campus', () {
    expect(liveHubCampusFor('pilani'), 'pilani');
    expect(liveHubCampusFor(null), 'goa');
    expect(shouldOpenLiveImmediately('hyderabad'), isTrue);
    expect(shouldOpenLiveImmediately(null), isFalse);
  });
}
