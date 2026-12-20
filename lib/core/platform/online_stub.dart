/// Tests set this to pretend the device is offline.
bool stubOnline = true;
bool get isOnline => stubOnline;
Stream<bool> get onlineChanges => const Stream.empty();
