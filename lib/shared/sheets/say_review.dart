import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:flutter/material.dart';

/// A failed review action, said plainly.
void sayReview(BuildContext context, Object e) =>
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(e is String ? e : problem(e))));
