import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:flutter/foundation.dart';

/// My links, shown when no filter is on or `f` matches.
enum ContribFilter { all, awaiting, approved, rejected }

bool filterMatches(ContribFilter f, LinkState s) => switch (f) {
  ContribFilter.all => true,
  ContribFilter.awaiting => s == LinkState.awaiting || s == LinkState.expired,
  ContribFilter.approved => s == LinkState.approved,
  ContribFilter.rejected => s == LinkState.rejected,
};

/// The Contribute board: which filter is on and which of my links it shows.
class ContributeController extends ChangeNotifier {
  ContribFilter filter = ContribFilter.all;

  void select(ContribFilter f) {
    filter = f;
    notifyListeners();
  }

  /// My links with their state: all of them for staff (no states), else the
  /// ones the filter lets through.
  List<(Resource, LinkState)> rows(
    List<Resource> all,
    DateTime now, {
    required bool direct,
  }) => [
    for (final r in all)
      if (linkStateOf(r, now) case final s?)
        if (direct || filterMatches(filter, s)) (r, s),
  ];

  /// Nothing added yet: the board shows the card and its button only.
  bool isFirst(List<Resource> all, {required bool direct}) =>
      !direct && all.isEmpty;

  /// What the empty list says.
  String emptyText(List<Resource> all, {required bool direct}) =>
      all.isEmpty || direct ? 'No links yet' : 'No ${filter.name} links.';
}
