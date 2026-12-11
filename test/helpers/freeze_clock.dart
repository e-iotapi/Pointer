import 'dart:ffi';

/// Stops the wall clock for the rest of the test (ui_check's clock shim,
/// agent_toolchains/ui_check/fakenow.c); a no-op without the shim.
void freezeClock() {
  final f = _freeze;
  if (f == null) return;
  f(1);
}

void unfreezeClock() => _freeze?.call(0);

final void Function(int)? _freeze = () {
  try {
    return DynamicLibrary.process()
        .lookupFunction<Void Function(Int32), void Function(int)>(
          'ui_check_freeze',
        );
  } on ArgumentError {
    return null;
  }
}();
