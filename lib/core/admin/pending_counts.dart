/// What waits for a maintainer on a campus, for a Controls at-a-glance card
/// (the card itself is deferred). No UI and no store of its own: each count
/// comes from a [PendingSource] that reads an existing cached store.
library;

/// Counts of work waiting on a campus; null where the count is not known
/// (not saved yet, or its load failed).
class ControlsPendingCounts {
  const ControlsPendingCounts({
    this.missingStructures,
    this.pendingVolunteers,
    this.pendingContributors,
    this.pendingLinks,
  });

  /// Offered courses with no evaluation scheme.
  final int? missingStructures;

  /// Open CR offers.
  final int? pendingVolunteers;

  /// Contributor requests awaiting approval.
  final int? pendingContributors;

  /// Submitted links awaiting approval.
  final int? pendingLinks;

  /// Every known count added up.
  int get total =>
      (missingStructures ?? 0) +
      (pendingVolunteers ?? 0) +
      (pendingContributors ?? 0) +
      (pendingLinks ?? 0);

  /// Whether no count is known.
  bool get isEmpty =>
      missingStructures == null &&
      pendingVolunteers == null &&
      pendingContributors == null &&
      pendingLinks == null;
}

/// One count of a campus: `peek` reads the saved copy synchronously (null
/// when not saved), `load` reads it cache-first.
typedef PendingSource = ({
  int? Function(String campus) peek,
  Future<int> Function(String campus) load,
});

/// Gathers the four counts. A missing source stays null.
class PendingCountsService {
  const PendingCountsService({
    this.missingStructures,
    this.pendingVolunteers,
    this.pendingContributors,
    this.pendingLinks,
  });

  final PendingSource? missingStructures,
      pendingVolunteers,
      pendingContributors,
      pendingLinks;

  /// The saved counts, read synchronously; null when none is saved.
  ControlsPendingCounts? peek(String campus) {
    final c = ControlsPendingCounts(
      missingStructures: missingStructures?.peek(campus),
      pendingVolunteers: pendingVolunteers?.peek(campus),
      pendingContributors: pendingContributors?.peek(campus),
      pendingLinks: pendingLinks?.peek(campus),
    );
    return c.isEmpty ? null : c;
  }

  /// Every count, loaded together through each store's cache-first read (no
  /// Firestore read while its marker holds). A failed load falls back to the
  /// saved count, else null, and never fails the rest.
  Future<ControlsPendingCounts> load(String campus) async {
    Future<int?> one(PendingSource? s) async {
      if (s == null) return null;
      try {
        return await s.load(campus);
      } on Object {
        return s.peek(campus);
      }
    }

    final (m, v, c, l) = await (
      one(missingStructures),
      one(pendingVolunteers),
      one(pendingContributors),
      one(pendingLinks),
    ).wait;
    return ControlsPendingCounts(
      missingStructures: m,
      pendingVolunteers: v,
      pendingContributors: c,
      pendingLinks: l,
    );
  }
}
