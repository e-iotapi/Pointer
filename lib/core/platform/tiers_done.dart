import 'package:cgpa_calculator/core/platform/tiers_done_stub.dart'
    if (dart.library.js_interop) 'package:cgpa_calculator/core/platform/tiers_done_web.dart'
    as impl;

/// Calls `window.__pointerTiersDone()` if the page defines it (the perf
/// script does, to mark when the last tier has loaded). No-op off web, and on
/// a page that does not define it.
void tiersDone() => impl.tiersDone();
