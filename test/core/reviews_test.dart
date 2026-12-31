import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/core/reviews/review_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ids are pseudonymous and stable', () {
    expect(hashedId('uid1', 'CS F111'), hashedId('uid1', 'CS F111'));
    expect(hashedId('uid1', 'CS F111'), isNot(hashedId('uid2', 'CS F111')));
    expect(hashedId('uid1', 'CS F111'), matches(RegExp(r'^[0-9a-f]{64}$')));
  });

  test('withHelpful bumps the count and keeps everything else', () {
    const r = Review(
      id: 'x',
      courseId: 'CS F111',
      stars: 4,
      recommend: true,
      campus: 'goa',
      term: '2026-1',
      helpful: 2,
    );
    final bumped = r.withHelpful(3);
    expect(bumped.helpful, 3);
    expect(bumped.stars, r.stars);
    expect(bumped.id, r.id);
  });

  test('old reviews without grade or marks still read', () {
    final r = Review.fromMap('x', 'c', {'stars': 3, 'recommend': true});
    expect(r.grade, isNull);
    expect(r.marks, isNull);
    expect(r.toMap().containsKey('grade'), isFalse);
  });

  test('stats add up; empty stats say nothing', () {
    const a = ReviewStats(count: 2, starSum: 9, recommendCount: 2);
    const b = ReviewStats(count: 2, starSum: 5, recommendCount: 0);
    expect((a + b).average, 3.5);
    expect((a + b).recommendPercent, 50);
    expect(const ReviewStats().average, isNull);
    expect(statsId('goa', 'p1'), 'goa_p1');
  });

  test('one review of the wrong shape does not hide the others', () async {
    final db = FakeFirebaseFirestore();
    Map<String, Object?> review([Map<String, Object?> odd = const {}]) => {
      'stars': 4,
      'recommend': true,
      'term': '2025-1',
      'professorId': null,
      'helpful': 0,
      'createdAt': 5,
      'updatedAt': 5,
      ...odd,
    };
    await db.doc('reviews/CS F111/campus/goa').set({
      'k': 'ok',
      'r': {
        'ok': review(),
        'stars': review({'stars': 'five'}),
        'date': review({'createdAt': 'yesterday'}),
        'prof': review({'professorId': 5}),
        'text': review({
          'text': {'a': 1},
        }),
        'word': 'not a review',
        'bare': <String, Object?>{},
      },
    });
    final got = await ReviewStore(db, uid: 'u1').all('CS F111', 'goa');
    expect({for (final r in got) r.id}, {'ok', 'bare'});
  });

  test('a moderator\'s list skips a review of the wrong shape', () async {
    final db = FakeFirebaseFirestore();
    for (final (id, stars) in [('a', 4 as Object), ('b', 'x'), ('c', 5)]) {
      await db.doc('reviews/CS F111/entries/$id').set({
        'courseId': 'CS F111',
        'campus': 'goa',
        'department': 'CS',
        'stars': stars,
        'createdAt': 5,
      });
    }
    final got = await ReviewStore(db, uid: 'u1').moderation('goa', 'CS');
    expect({for (final r in got) r.id}, {'a', 'c'});
  });

  test('post, edit, vote, hide and unhide move the counters', () async {
    final db = FakeFirebaseFirestore();
    final roles = RoleStore(db, me: 'p@goa.bits-pilani.ac.in', myName: 'P');
    final me = ReviewStore(db, uid: 'u1', roles: roles);
    final other = ReviewStore(db, uid: 'u2', roles: roles);

    Future<ReviewStats> course() => me.stats('CS F111', 'goa');
    Future<ReviewStats> prof() =>
        me.stats('CS F111', 'goa', professorIds: ['p1']);

    await me.save(
      courseId: 'CS F111',
      campus: 'goa',
      term: '2025-1',
      professorId: 'p1',
      stars: 4,
      recommend: true,
      grade: 'A',
      marks: 90,
      text: '  Fair grading.  ',
    );
    var r = (await me.mine('CS F111'))!;
    expect(r.id, hashedId('u1', 'CS F111'));
    expect(r.text, 'Fair grading.');
    expect(r.grade, 'A');
    expect(r.marks, 90);
    expect(Review.fromMap('x', 'c', r.toMap()).marks, 90);
    final copy =
        await db
            .collection('reviews')
            .doc('CS F111')
            .collection('campus')
            .doc('goa')
            .get();
    expect(copy.data()!['r'][r.id]['grade'], 'A');
    expect((await course()).count, 1);
    expect((await prof()).average, 4);

    await me.save(
      courseId: 'CS F111',
      campus: 'goa',
      term: '2025-1',
      professorId: 'p1',
      stars: 2,
      recommend: false,
      grade: 'ND',
      before: r,
    );
    r = (await me.mine('CS F111'))!;
    // +2 for the review, nothing for the edit (owner, 2026-10-06).
    final points =
        (await db
                .collection('contributors')
                .doc('p@goa.bits-pilani.ac.in')
                .get())
            .data();
    expect(points?['points'], 2);
    expect(r.text, isNull);
    expect(r.grade, 'ND');
    expect(r.marks, isNull);
    expect((await course()).count, 1);
    expect((await course()).average, 2);
    expect((await prof()).recommendPercent, 0);

    expect(await other.vote(r), isTrue);
    expect((await me.mine('CS F111'))!.helpful, 1);
    final by = await me.byProfessor('CS F111', 'goa');
    expect(by.keys, ['p1']);
    expect((await me.mostReviewed('goa')).single.courseId, 'CS F111');
    expect((await me.index('goa'))['CS F111']!.count, 1);
    expect((await me.all('CS F111', 'goa')).single.id, r.id);

    await me.hide(r, 'Names a person');
    r = (await me.mine('CS F111'))!;
    expect(r.hidden, isTrue);
    expect(r.reason, 'Names a person');
    expect(Review.fromMap('x', 'c', r.toMap()).reason, 'Names a person');
    expect((await course()).count, 0);
    final hidden = await me.moderation('goa', 'CS', hidden: true);
    expect(hidden.single.id, r.id);

    await me.unhide(r);
    r = (await me.mine('CS F111'))!;
    final back =
        await db
            .collection('reviews')
            .doc('CS F111')
            .collection('campus')
            .doc('goa')
            .get();
    expect(back.data()!['r'][r.id]['grade'], 'ND'); // grade survives an unhide
    expect((await course()).count, 1);
    expect((await db.collection('audit').get()).docs, hasLength(2));
  });
}
