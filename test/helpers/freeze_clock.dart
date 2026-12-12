import 'dart:ffi';

/// Stops the wall clock (ui_check's clock shim,
/// agent_toolchains/ui_check/fakenow.c); a no-op without the shim. Under
/// ui_check the clock already starts stopped at UI_CHECK_NOW and stays there
/// for the whole run, so a card needs no call. [unfreezeClock] lets it run on
/// from UI_CHECK_NOW (real time plus the shim's shift).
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
