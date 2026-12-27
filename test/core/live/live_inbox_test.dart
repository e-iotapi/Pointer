import 'dart:async';
import 'dart:convert';

import 'package:cgpa_calculator/core/live/live_channel.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChannel implements LiveChannel {
  final _in = StreamController<String>();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<String> get messages => _in.stream;

  @override
  void send(String frame) =>
      sent.add(jsonDecode(frame) as Map<String, dynamic>);

  @override
  void close() {
    if (!_in.isClosed) _in.close();
  }

  void push(Map<String, Object?> m) => _in.add(jsonEncode(m));
}

void main() {
  late List<_FakeChannel> chans;
  int? stored;
  var reads = 0;
  var failRead = false;

  void start({Duration gap = Duration.zero}) {
    LiveHeads.start(
      'goa',
      () async => 'tok',
      baseUrl: 'https://worker.test',
      connect: (_, _) async {
        final c = _FakeChannel();
        chans.add(c);
        return c;
      },
      onInbox: () async {
        reads++;
        if (failRead) throw StateError('offline');
      },
      loadInbox: () => stored,
      saveInbox: (n) => stored = n,
      retry: (_) => Duration.zero,
      inboxGap: gap,
    );
  }

  setUp(() {
    chans = [];
    stored = null;
    reads = 0;
    failRead = false;
  });

  tearDown(LiveHeads.stop);

  test('hello with inbox 0 sets baseline without calling onInbox', () async {
    start();
    await pumpEventQueue();
    chans.single.push({
      't': 'hello',
      'head': <String, int>{},
      'me': 1,
      'inbox': 0,
    });
    await pumpEventQueue();
    expect(reads, 0);
    expect(stored, 0);
  });

  test('hello with positive inbox on fresh device reads once and saves', () async {
    start();
    await pumpEventQueue();
    chans.single.push({
      't': 'hello',
      'head': <String, int>{},
      'me': 1,
      'inbox': 2,
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reads, 1);
    expect(stored, 2);
  });

  test('inbox frame triggers read once per counter change; failure keeps old counter',
      () async {
    stored = 1;
    start();
    await pumpEventQueue();
    final c = chans.single;
    c.push({'t': 'hello', 'head': <String, int>{}, 'me': 1, 'inbox': 1});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reads, 0);

    // Failed read does not advance saved counter.
    failRead = true;
    c.push({'t': 'inbox', 'v': 2});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reads, 1);
    expect(stored, 1);

    // Retry succeeds and saves counter.
    failRead = false;
    c.push({'t': 'inbox', 'v': 2});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reads, 2);
    expect(stored, 2);

    // Same counter again is a no-op.
    c.push({'t': 'inbox', 'v': 2});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reads, 2);
  });

  test('pokeInbox sends validated email frame', () async {
    start();
    await pumpEventQueue();
    LiveHeads.pokeInbox('');
    LiveHeads.pokeInbox('${'a' * 255}@goa.bits-pilani.ac.in');
    LiveHeads.pokeInbox('sam@goa.bits-pilani.ac.in');
    expect(chans.single.sent, [
      {'t': 'pokeInbox', 'email': 'sam@goa.bits-pilani.ac.in'},
    ]);
  });
}
