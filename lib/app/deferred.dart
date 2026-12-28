import 'package:flutter/material.dart';

/// One deferred library: loads on first use, and a failed load is not kept,
/// so the next visit (or Retry) loads again.
class DeferredLib {
  DeferredLib(this._open);
  final Future<void> Function() _open;
  Future<void>? _load;
  bool _ready = false;

  Future<void> load() =>
      _load ??= _open().then(
        (_) => _ready = true,
        onError: (Object e, StackTrace st) {
          _load = null;
          Error.throwWithStackTrace(e, st);
        },
      );

  /// [page] once this library has loaded (a loader screen until then).
  Widget page(Widget Function() page) =>
      DeferredPage(key: ValueKey(this), load: load, loaded: _ready, page: page);
}

/// Shows [page] once the deferred library behind [load] has loaded. While it
/// loads: a spinner. If it fails (offline, a part not cached): a message
/// with Retry, never a crash.
class DeferredPage extends StatefulWidget {
  const DeferredPage({
    super.key,
    required this.load,
    required this.page,
    this.loaded = false,
  });

  /// True once [load] has completed: [page] then draws in the first frame
  /// (a FutureBuilder on a done future still shows one waiting frame).
  final bool loaded;

  /// Starts (or joins) the load; completes when the library is loaded.
  final Future<void> Function() load;

  /// Builds the page; called only after [load] completes.
  final Widget Function() page;

  @override
  State<DeferredPage> createState() => _DeferredPageState();
}

class _DeferredPageState extends State<DeferredPage> {
  Future<void>? _future;

  @override
  void initState() {
    super.initState();
    if (!widget.loaded) _future = widget.load();
  }

  @override
  void didUpdateWidget(DeferredPage old) {
    super.didUpdateWidget(old);
    // A different library under the same element: start over, never call
    // the page of a library that has not loaded.
    if (old.load != widget.load) {
      _future = widget.loaded ? null : widget.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _future;
    if (f == null) return widget.page();
    return FutureBuilder(
      future: f,
      builder: (context, s) {
        if (s.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      'Could not load this screen. Check your connection.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  TextButton(
                    onPressed:
                        () => setState(() {
                          _future = widget.load();
                        }),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        return s.connectionState == ConnectionState.done
            ? widget.page()
            // An AppBar so a slow load can be left with Back.
            : Scaffold(
              appBar: AppBar(),
              body: const Center(child: CircularProgressIndicator()),
            );
      },
    );
  }
}
