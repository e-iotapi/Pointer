/// A store refusing a write for a reason the screen words itself (the
/// contract's typed errors). Firestore failures stay `FirebaseException`.
class StoreError implements Exception {
  const StoreError(this.code);

  /// A short machine code ("exists", "badName", "taken").
  final String code;

  @override
  String toString() => '$runtimeType($code)';
}

/// Someone else saved the offering after it was opened here: saving would put
/// back what they changed.
class OfferingChanged extends StoreError {
  const OfferingChanged() : super('changed');
}
