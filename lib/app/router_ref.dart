import 'package:go_router/go_router.dart';

/// The app's router, set where `router.dart` builds it, so a feature (the
/// tour) can steer it without importing the file that imports every page.
/// Null until then (widget tests that never build the router): the tour
/// then sees Home and its pushes and pops do nothing.
GoRouter? appRouterRef;
