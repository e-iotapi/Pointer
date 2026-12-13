import 'package:cgpa_calculator/core/calendar/filter.dart';

/// What a source is asked for: days [from] to [to] inclusive. [today] is passed
/// in, never read from the clock.
class CalQuery {
  const CalQuery({
    required this.from,
    required this.to,
    required this.today,
    this.filter = CalFilter.all,
  });
  final String from, to, today;
  final CalFilter filter;
}
