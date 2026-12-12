import 'package:cgpa_calculator/features/contribute/leaderboard_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('leaderboard', () {
    test('ordinals, rank and medal places', () {
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 101, 112].map(ordinal), [
        '1st',
        '2nd',
        '3rd',
        '4th',
        '11th',
        '12th',
        '13th',
        '21st',
        '22nd',
        '101st',
        '112th',
      ]);
      final board = [
        for (var i = 0; i < 7; i++)
          (username: 'u$i', points: 40 - i, tag: null),
      ];
      expect(rankOf((board: board, mine: 'u3')), 4);
      expect(rankOf((board: board, mine: 'zz')), isNull);
      expect(rankOf((board: board, mine: null)), isNull);
      expect(topPlaces(board), hasLength(medalPlaces));
    });
  });
}
