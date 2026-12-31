import 'package:cloud_firestore/cloud_firestore.dart';

/// A [Transaction] in the shape the batch helpers take (`logInto`,
/// `bumpOfferings`, `ActivityStore.touch`), so a save that must check a document
/// first writes through the same code. The transaction commits by itself.
class TransactionBatch implements WriteBatch {
  TransactionBatch(this._tx);

  final Transaction _tx;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _tx.set(document, data, options);

  @override
  void update<T>(DocumentReference<T> document, T data) =>
      _tx.update(document, data as Map<Object, Object?>);

  @override
  void delete(DocumentReference document) => _tx.delete(document);

  @override
  Future<void> commit() =>
      throw UnsupportedError('a transaction commits when its handler returns');
}
