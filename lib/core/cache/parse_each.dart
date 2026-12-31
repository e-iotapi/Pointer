import 'package:flutter/foundation.dart';

/// [parse] of each of [items], in order, without those it throws on: one
/// entry of the wrong shape in a shared document must not hide the others.
List<T> parseEach<E, T>(Iterable<E> items, T Function(E) parse) {
  final out = <T>[];
  for (final item in items) {
    try {
      out.add(parse(item));
    } on Object catch (e) {
      debugPrint('[Pointer parse] skipped an entry: ${e.runtimeType}');
    }
  }
  return out;
}
