// The live socket (docs/topics/04_quota_and_perf.md): markers and the personal version
// arrive over one WebSocket; tests drive it with a fake channel.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/live/live_channel.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/roles/maintain_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class FakeChannel implements LiveChannel {
  final in_ = StreamController<String>();
  final sent = <Map<String, dynamic>>[];
  bool closed = false;
  @override
  Stream<String> get messages => in_.stream;
  @override
  void send(String frame) =>
      sent.add(jsonDecode(frame) as Map<String, dynamic>);
  @override
  void close() {
    closed = true;
    if (!in_.isClosed) in_.close();
  }

  void push(Map<String, Object?> m) => in_.add(jsonEncode(m));
  void drop() => in_.close();
}

void main() {
  late Directory dir;
  late List<FakeChannel> chans;
  late List<(String, List<String>)> dials;
  var failConnect = 0; // fail this many connects first
  var pulls = 0;
  int? stored; // the persisted last `me`
  var roleReads = 0;
  int? rolesSeen; // the persisted roles counter

  Future<LiveChannel> connect(String url, List<String> protocols) async {
    dials.add((url, protocols));
    if (failConnect > 0) {
      failConnect--;
      throw StateError('refused');
    }
    final c = FakeChannel();
    chans.add(c);
    return c;
  }

  void start({
    Future<String?> Function()? token,
    Future<void> Function()? visible,
  }) => LiveHeads.start(
    'goa',
    token ?? () async => 'tok',
    baseUrl: 'https://live.example',
    connect: connect,
    onMe: () async => pulls++,
    loadMe: () => stored,
    saveMe: (n) => stored = n,
    onRoles: () async => roleReads++,
    loadRoles: () => rolesSeen,
    saveRoles: (n) => rolesSeen = n,
    retry: (_) => const Duration(milliseconds: 5),
    visible: visible ?? () async {},
    pokeDelay: const Duration(milliseconds: 40),
    rolesGap: const Duration(milliseconds: 60),
  );

  Map<String, dynamic> savedV() =>
      (jsonDecode(sharedCacheBox!.get('head|goa') as String) as Map)['v']['v']
          as Map<String, dynamic>;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_live');
    Hive.init(dir.path);
    await openSharedCache();
    // A head the app already holds: catalogue 3, resources at 4.
    await sharedCacheBox!.put(
      'head|goa',
      jsonEncode({
        'at': 123,
        'v': const Head(catalog: 3, v: {'resources': 4}).toMap(),
        'ver': null,
      }),
    );
    chans = [];
    dials = [];
    failConnect = 0;
    pulls = 0;
    stored = null;
    roleReads = 0;
    rolesSeen = null;
  });
  tearDown(() async {
    LiveHeads.stop();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('off without a URL', () async {
    LiveHeads.start('goa', () async => 'tok', connect: connect);
    await pumpEventQueue();
    expect(dials, isEmpty);
  });

  test('dials /live/<campus> with the token as a subprotocol', () async {
    start();
    await pumpEventQueue();
    expect(dials.single.$1, 'wss://live.example/live/goa');
    expect(dials.single.$2, ['pointer', 'tok']);
  });

  test(
    'hello saves the head: moved paths reach the cache, and versions go live',
    () async {
      expect(versionsLive, isFalse);
      start();
      await pumpEventQueue();
      chans.single.push({
        't': 'hello',
        'head': {'resources': 6, 'reps': 1},
        'me': 9,
      });
      await pumpEventQueue();
      expect(savedV(), {'resources': 6, 'reps': 1});
      expect(versionsLive, isTrue);
      // The rest of the head and its age are untouched, so a load now sees the
      // new marker without the head being treated as fresh.
      final m = jsonDecode(sharedCacheBox!.get('head|goa') as String) as Map;
      expect(m['at'], 123);
      expect((m['v'] as Map)['catalog'], 3);
    },
  );

  test('head merges what differs; a lower number replaces the saved one',
      () async {
    start();
    await pumpEventQueue();
    final c = chans.single;
    c.push({
      't': 'hello',
      'head': {'resources': 4, 'reps': 1},
      'me': 1,
    });
    await pumpEventQueue();
    c.push({
      't': 'head',
      'v': {'resources': 5},
    });
    await pumpEventQueue();
    expect(savedV(), {'resources': 5, 'reps': 1});
    c.push({
      't': 'head',
      'v': {'resources': 3, 'reps': 0},
    }); // lower: replaces, so a reader refetches
    await pumpEventQueue();
    expect(savedV(), {'resources': 3, 'reps': 0});
  });

  test('o: numbers are scheme versions, saved under offerings', () async {
    start();
    await pumpEventQueue();
    chans.single.push({
      't': 'head',
      'v': {'o:CS F372|2026-27-1': 2, 'resources': 4},
    });
    await pumpEventQueue();
    final m = jsonDecode(sharedCacheBox!.get('head|goa') as String) as Map;
    final head = Head.fromMap(m['v'] as Map);
    expect(head.offering('CS F372', '2026-27-1'), 2);
    expect(savedV(), {'resources': 4});
  });

  test('an empty hello (hub read failed) does not count as live', () async {
    start();
    await pumpEventQueue();
    chans.single.push({'t': 'hello', 'head': <String, int>{}, 'me': 1});
    await pumpEventQueue();
    expect(versionsLive, isFalse);
  });

  test('versionsLive drops with the connection', () async {
    start();
    await pumpEventQueue();
    chans.single.push({'t': 'hello', 'head': {'resources': 1}, 'me': 1});
    await pumpEventQueue();
    expect(versionsLive, isTrue);
    chans.single.drop();
    await pumpEventQueue();
    expect(versionsLive, isFalse);
  });

  test('poke sends only the path, as JSON', () async {
    start();
    await pumpEventQueue();
    LiveHeads.poke('reviews/CS F111');
    expect(chans.single.sent, [
      {'t': 'poke', 'path': 'reviews/CS F111'},
    ]);
  });

  test('saving a scheme pokes the hub', () async {
    start();
    await pumpEventQueue();
    final roles = RoleStore(FakeFirebaseFirestore(), me: 'p@x.com', myName: 'P');
    await MaintainStore(roles).save(
      const Offering(
        courseId: 'CS F372',
        campus: 'goa',
        term: '2026-27-1',
        components: [],
        updatedAt: 1,
      ),
      'Saved',
    );
    expect(chans.single.sent, [
      {'t': 'poke', 'path': 'offerings'},
    ]);
  });

  test('a poke with nobody listening is dropped, not queued', () async {
    LiveHeads.poke('resources'); // not started
    start();
    await pumpEventQueue();
    expect(chans.single.sent, isEmpty);
  });

  test('pokeMe is debounced: one frame after the last call', () async {
    start();
    await pumpEventQueue();
    LiveHeads.pokeMe();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    LiveHeads.pokeMe();
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(chans.single.sent, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(chans.single.sent, [
      {'t': 'pokeMe'},
    ]);
  });

  test(
    'me above the last seen pulls; the hello only sets the baseline',
    () async {
      start();
      await pumpEventQueue();
      final c = chans.single;
      c.push({'t': 'hello', 'head': <String, int>{}, 'me': 5});
      await pumpEventQueue();
      expect(pulls, 0);
      c.push({'t': 'me', 'v': 5}); // not greater
      await pumpEventQueue();
      expect(pulls, 0);
      c.push({'t': 'me', 'v': 6});
      await pumpEventQueue();
      expect(pulls, 1);
      c.push({'t': 'me', 'v': 4}); // the counter went back: a reset
      await pumpEventQueue();
      expect(pulls, 2);
      expect(stored, 4);
    },
  );

  test(
    'a cold launch pulls when hello me is above the saved one, then saves it',
    () async {
      stored = 5;
      start();
      await pumpEventQueue();
      chans.single.push({'t': 'hello', 'head': <String, int>{}, 'me': 7});
      await pumpEventQueue();
      expect(pulls, 1);
      expect(stored, 7);
    },
  );

  test(
    'our own pokeMe echo is saved without a pull; a bigger jump pulls',
    () async {
      stored = 5;
      start();
      await pumpEventQueue();
      final c = chans.single;
      c.push({'t': 'hello', 'head': <String, int>{}, 'me': 5});
      await pumpEventQueue();
      LiveHeads.pokeMe();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      c.push({'t': 'me', 'v': 6}); // our own write, echoed
      await pumpEventQueue();
      expect(pulls, 0);
      expect(stored, 6);
      LiveHeads.pokeMe();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      c.push({'t': 'me', 'v': 8}); // ours and another device's
      await pumpEventQueue();
      expect(pulls, 1);
      expect(stored, 8);
    },
  );

  test('three failed connects stop it for the session', () async {
    failConnect = 99;
    start();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(dials.length, 3);
    LiveHeads.poke('resources'); // harmless
  });

  test('a missing token counts as a failed connect', () async {
    start(token: () async => null);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(dials, isEmpty);
    expect(LiveHeads.gaveUp, isTrue);
  });

  test(
    'a real drop reconnects; a good session resets the failure count',
    () async {
      start();
      await pumpEventQueue();
      chans.single.push({'t': 'hello', 'head': <String, int>{}, 'me': 1});
      await pumpEventQueue();
      failConnect = 2;
      chans.single.drop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dials.length, 4); // 1 ok, 2 refused, 1 ok
      chans.last.push({'t': 'hello', 'head': <String, int>{}, 'me': 1});
      await pumpEventQueue();
      failConnect = 2;
      chans.last.drop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dials.length, 7); // not given up: the earlier failures were reset
      expect(LiveHeads.gaveUp, isFalse);
    },
  );

  test('a drop on a hidden page reconnects only once it is visible', () async {
    final shown = Completer<void>();
    start(visible: () => shown.future);
    await pumpEventQueue();
    expect(dials.length, 1); // the first connect does not wait
    chans.single.push({'t': 'hello', 'head': {'resources': 4}, 'me': 1});
    await pumpEventQueue();
    chans.single.drop();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(dials.length, 1); // far past the 5 ms retry
    expect(versionsLive, isFalse);
    expect(LiveHeads.gaveUp, isFalse); // hidden time uses up no attempts
    shown.complete();
    await pumpEventQueue();
    expect(dials.length, 2);
    chans.last.push({'t': 'hello', 'head': {'resources': 5}, 'me': 1});
    await pumpEventQueue();
    expect(savedV(), {'resources': 5}); // what moved meanwhile
    expect(versionsLive, isTrue);
  });

  test('stop while waiting for a hidden page: coming back dials nothing', () async {
    final shown = Completer<void>();
    start(visible: () => shown.future);
    await pumpEventQueue();
    chans.single.drop();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    LiveHeads.stop();
    shown.complete();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(dials.length, 1);
  });

  group('headFor while live', () {
    late int fetches;
    Future<Head?> read(String campus, {bool awaitStale = false}) => headFor(
      campus,
      db: FakeFirebaseFirestore(),
      awaitStale: awaitStale,
      worker: (_) async {
        fetches++;
        return {'catalog': 4, 'v': {'resources': 9}};
      },
    );
    Future<void> save(String campus, Duration age) => sharedCacheBox!.put(
      'head|$campus',
      jsonEncode({
        'at': DateTime.now().subtract(age).millisecondsSinceEpoch,
        'v': const Head(catalog: 3, v: {'resources': 4}).toMap(),
        'ver': null,
      }),
    );
    Future<void> hello(Map<String, int> head) async {
      start();
      await pumpEventQueue();
      chans.single.push({'t': 'hello', 'head': head, 'me': 1});
      await pumpEventQueue();
    }

    setUp(() async {
      fetches = 0;
      await save('goa', const Duration(hours: 7)); // past headMaxAge
    });

    test('a hello that carried the head: no HTTP fetch, its markers are used', () async {
      await hello({'resources': 6});
      expect(versionsLive, isTrue);
      expect((await read('goa'))!.version('resources'), 6);
      await pumpEventQueue();
      expect(fetches, 0);
    });

    test('no live socket, an empty hello or a drop: it fetches as before', () async {
      await read('goa');
      await pumpEventQueue();
      expect(fetches, 1);
      await save('goa', const Duration(hours: 7));
      await hello({}); // the hub could not read Firestore
      await read('goa');
      await pumpEventQueue();
      expect(fetches, 2);
      await save('goa', const Duration(hours: 7));
      chans.single.push({'t': 'hello', 'head': {'resources': 6}, 'me': 1});
      await pumpEventQueue();
      chans.single.drop();
      await pumpEventQueue();
      await read('goa');
      await pumpEventQueue();
      expect(fetches, 3);
    });

    test('still fetches another campus, a copy over a day old, and nothing saved', () async {
      await save('pilani', const Duration(hours: 7));
      await hello({'resources': 6});
      await read('pilani');
      await pumpEventQueue();
      expect(fetches, 1);
      await save('goa', const Duration(hours: 25));
      await read('goa');
      await pumpEventQueue();
      expect(fetches, 2);
      await sharedCacheBox!.delete('head|goa');
      await read('goa');
      expect(fetches, 3);
    });

    test('the catalogue check still fetches: frames carry no catalogue version', () async {
      await hello({'resources': 6});
      expect((await read('goa', awaitStale: true))!.catalog, 4);
      expect(fetches, 1);
    });
  });

  test('stop closes the socket and does not reconnect', () async {
    start();
    await pumpEventQueue();
    LiveHeads.stop();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(chans.single.closed, isTrue);
    expect(dials.length, 1);
  });

  test('poke names the campuses bumpPath noted for its path, else none', () async {
    start();
    await pumpEventQueue();
    LiveHeads.noteBump('hyderabad', 'resources');
    LiveHeads.noteBump('goa', 'resources');
    LiveHeads.noteBump('pilani', 'terms');
    LiveHeads.poke('resources');
    LiveHeads.poke('resources'); // noted once: the second names nothing
    LiveHeads.poke('reps');
    expect(chans.single.sent, [
      {'t': 'poke', 'path': 'resources', 'campuses': ['goa', 'hyderabad']},
      {'t': 'poke', 'path': 'resources'},
      {'t': 'poke', 'path': 'reps'},
    ]);
  });

  test('pokeUser sends the address and nothing else', () async {
    start();
    await pumpEventQueue();
    LiveHeads.pokeUser('sam@goa.bits-pilani.ac.in');
    LiveHeads.pokeUser('');
    expect(chans.single.sent, [
      {'t': 'pokeUser', 'email': 'sam@goa.bits-pilani.ac.in'},
    ]);
  });

  test('a moved marker ticks liveMoved; an unchanged one does not', () async {
    start();
    await pumpEventQueue();
    chans.single.push({'t': 'hello', 'head': {'resources': 4}, 'me': 1});
    await pumpEventQueue();
    final before = liveMoved.value;
    chans.single.push({'t': 'head', 'v': {'resources': 4}});
    await pumpEventQueue();
    expect(liveMoved.value, before);
    chans.single.push({'t': 'head', 'v': {'resources': 5}});
    await pumpEventQueue();
    expect(liveMoved.value, before + 1);
  });

  test('#contact: the first hash is a baseline; a change drops the saved contact (BRK-014)', () async {
    await sharedCacheBox!.put(
      'head|goa',
      jsonEncode({
        'at': 123,
        'v': const Head(v: {'resources': 4}, contact: {'contactName': 'A'}).toMap(),
        'ver': null,
      }),
    );
    await sharedCacheBox!.put('contact|public', 'old');
    start();
    await pumpEventQueue();
    final before = liveMoved.value;
    chans.single.push({'t': 'hello', 'head': {'resources': 4, '#contact': 7}, 'me': 1});
    await pumpEventQueue();
    Map saved() => (jsonDecode(sharedCacheBox!.get('head|goa') as String) as Map)['v'] as Map;
    expect(liveMoved.value, before);
    expect(saved()['contact'], {'contactName': 'A'});
    expect(sharedCacheBox!.get('contact|public'), 'old');
    chans.single.push({'t': 'head', 'v': {'#contact': 7}});
    await pumpEventQueue();
    expect(liveMoved.value, before);
    chans.single.push({'t': 'head', 'v': {'#contact': 8}});
    await pumpEventQueue();
    expect(liveMoved.value, before + 1);
    expect(saved().containsKey('contact'), isFalse);
    expect(sharedCacheBox!.get('contact|public'), isNull);
  });

  test('roles: the first counter is the baseline; a later one reads roles once', () async {
    start();
    await pumpEventQueue();
    final c = chans.single;
    c.push({'t': 'hello', 'head': <String, int>{}, 'me': 1, 'roles': 3});
    await pumpEventQueue();
    expect(roleReads, 0);
    expect(rolesSeen, 3);
    c.push({'t': 'roles', 'v': 3}); // nothing new
    c.push({'t': 'roles', 'v': 4});
    await pumpEventQueue();
    expect(roleReads, 1);
    expect(rolesSeen, 4);
  });

  test('roles changed while the app was closed: the next hello reads them', () async {
    rolesSeen = 2;
    start();
    await pumpEventQueue();
    chans.single.push({'t': 'hello', 'head': <String, int>{}, 'me': 1, 'roles': 5});
    await pumpEventQueue();
    expect(roleReads, 1);
    expect(rolesSeen, 5);
  });

  test('roles frames in a burst are one read of the newest, and a later one still lands', () async {
    start();
    await pumpEventQueue();
    final c = chans.single;
    c.push({'t': 'hello', 'head': <String, int>{}, 'me': 1, 'roles': 1});
    await pumpEventQueue();
    c.push({'t': 'roles', 'v': 2});
    c.push({'t': 'roles', 'v': 3});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(roleReads, 1);
    expect(rolesSeen, 3);
    c.push({'t': 'roles', 'v': 4}); // inside the gap: held, then read
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(roleReads, 1);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(roleReads, 2);
    expect(rolesSeen, 4);
  });
}
