import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// The fake Firestore with transactions that behave: the package's own drops
/// `merge`, so a merged set replaced the whole document, and writes one by one.
/// Here the writes go through a batch and land together at the end.
class TxFirestore extends FakeFirebaseFirestore {
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final tx = _BatchTransaction(batch());
    final out = await transactionHandler(tx);
    if (tx.wrote) await tx.batch.commit();
    return out;
  }
}

class _BatchTransaction implements Transaction {
  _BatchTransaction(this.batch);
  final WriteBatch batch;
  bool wrote = false;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) {
    if (wrote) throw StateError('a transaction reads before it writes');
    return documentReference.get();
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    wrote = true;
    batch.set(documentReference, data, options);
    return this;
  }

  @override
  Transaction update(
    DocumentReference documentReference,
    Map<Object, Object?> data,
  ) {
    wrote = true;
    batch.update<Object?>(documentReference, data);
    return this;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    wrote = true;
    batch.delete(documentReference);
    return this;
  }
}
