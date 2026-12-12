import 'package:cgpa_calculator/core/contrib/leaderboard_store.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';

/// The campus board and my username on it (null when I have none).
typedef LeaderData = ({List<LeaderEntry> board, String? mine});

String leaderKey(String campus) => 'lb-ui|$campus';

Future<LeaderData> loadLeader(String campus) async {
  final board = await leaderboardStore!.of(campus);
  final me = await contributorStore!.me(campus);
  return (board: board, mine: me.username);
}

/// [loadLeader] from the saved copies; null when the board is not saved.
LeaderData? peekLeader(String campus) {
  final board = leaderboardStore?.peek(campus);
  if (board == null) return null;
  final s = contributorStore!;
  return (board: board, mine: s.peekMe(s.roles.me)?.username);
}

/// My place on [d], 1-based, or null when I am not on the board.
int? rankOf(LeaderData d) {
  final i = d.board.indexWhere((e) => e.username == d.mine);
  return d.mine == null || i < 0 ? null : i + 1;
}

/// 1st, 2nd, 3rd, 4th ... 11th, 12th, 13th, 21st.
String ordinal(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  return '$n${teen ? 'th' : const ['th', 'st', 'nd', 'rd'][n % 10 < 4 ? n % 10 : 0]}';
}

/// How many places get a medal; the rest are plain rows.
const medalPlaces = 5;

/// The medal places of [board].
List<LeaderEntry> topPlaces(List<LeaderEntry> board) =>
    board.take(medalPlaces).toList();
