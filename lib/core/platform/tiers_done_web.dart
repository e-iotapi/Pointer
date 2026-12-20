import 'dart:js_interop';
import 'dart:js_interop_unsafe';

void tiersDone() {
  final f = globalContext['__pointerTiersDone'];
  if (f.isA<JSFunction>()) (f as JSFunction).callAsFunction();
}
