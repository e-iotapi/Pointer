import 'package:cgpa_calculator/core/live/live_heads.dart' show liveMoved;
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/load/quota_guard.dart';
import 'package:cgpa_calculator/core/platform/online.dart' show isOnline;
import 'package:cgpa_calculator/core/roles/session.dart' show myRoles;
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/no_connection.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:flutter/material.dart';

/// What each keyed [Loaded] screen last showed, for this app session: a
/// screen opened again shows it at once and refreshes behind it (TM-16).
final _loadedCache = <String, Object?>{};
final _loadedInFlight = <String, Future<Object?>>{};

/// Loads [key] once even when a prefetch and the screen ask together.
Future<T> _loadKeyed<T>(String key, Future<T> Function() load) async =>
    await (_loadedInFlight[key] ??= load()
            .then<Object?>((v) => _loadedCache[key] = v)
            .whenComplete(() {
              _loadedInFlight.remove(key);
            }))
        as T;

/// Loads the screen keyed [key] in the background, so it opens with data.
/// A failure is dropped: the screen loads (and reports) it on open.
Future<void> prefetchLoaded<T>(String key, Future<T> Function() load) =>
    _loadKeyed(key, load).then((_) {}, onError: (Object _) {});

/// Loads [load] and shows a spinner, the error, or [builder]'s result. With
/// a [cacheKey], a screen opened before shows its last data at once while
/// [load] refreshes it, and a failed refresh keeps that data.
class Loaded<T> extends StatefulWidget {
  const Loaded({
    super.key,
    required this.load,
    this.builder,
    this.gated,
    this.cacheKey,
    this.peek,
    this.serverOnly = false,
    this.offline,
    this.liveReload = true,
    this.frame,
  }) : assert(builder != null || gated != null);
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload)? builder;

  /// Like [builder], told whether the data is only a saved copy (the fresh
  /// load has not completed): the screen disables every action that writes
  /// until it is false.
  final Widget Function(BuildContext, T, VoidCallback reload, bool saved)?
  gated;
  final String? cacheKey;

  /// The store's saved copy, read synchronously: drawn in the first frame
  /// until [load] completes. Null when there is none.
  final T? Function()? peek;

  /// Data only the server has (reviews, resources, course pages): offline
  /// with nothing saved shows the kit's No connection, not the error.
  final bool serverOnly;

  /// Whether the device is offline now (tests); defaults to the real one.
  final bool Function()? offline;

  /// Load again when a live marker moves. False for screens whose downloaded
  /// data updates only when the student reopens them (load on open).
  final bool liveReload;

  /// Wraps the spinner, the error and No connection, so a screen keeps its
  /// header and tabs while it has no data to draw.
  final Widget Function(Widget body)? frame;

  @override
  State<Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends State<Loaded<T>> {
  /// The latest data a load completed with: preferred over the first peek.
  T? _last;

  /// The failed load already reported, so a rebuild doesn't report it again.
  Future<T>? _toldFailed;

  // A live marker moved: load again. The stores refetch only what moved, so
  // a screen whose data did not move costs no reads.
  void _onLive() {
    if (mounted && widget.liveReload && !backgroundPaused) _reload();
  }

  // The person's roles changed (live): draw again with them, no new load.
  void _onRoles() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    liveMoved.addListener(_onLive);
    myRoles.addListener(_onRoles);
  }

  @override
  void dispose() {
    liveMoved.removeListener(_onLive);
    myRoles.removeListener(_onRoles);
    super.dispose();
  }

  Widget _framed(Widget body) => widget.frame?.call(body) ?? body;

  Widget _draw(BuildContext context, T v, bool saved) =>
      widget.gated?.call(context, v, _reload, saved) ??
      widget.builder!(context, v, _reload);

  late Future<T> _f = switch (widget.cacheKey) {
    final key? => _loadKeyed(key, widget.load),
    null => widget.load(),
  };

  // A peek is only a hint (e.g. no store signed in yet): never let it throw.
  late final T? _peeked = () {
    try {
      return widget.peek?.call();
    } on Object catch (e) {
      debugPrint('[Pointer] peek failed: $e');
      return null;
    }
  }();

  bool get _cached =>
      widget.cacheKey != null && _loadedCache.containsKey(widget.cacheKey);

  /// A fresh load (after a change): never shares an earlier one in flight.
  void _reload() => setState(() {
    final key = widget.cacheKey;
    _f =
        (key == null
              ? widget.load()
              : widget.load().then((v) => _loadedCache[key] = v))
          ..ignore();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _f,
    builder: (context, s) {
      if (s.hasData && s.connectionState == ConnectionState.done) {
        _last = s.data as T;
        return _draw(context, s.data as T, false);
      }
      if ((_cached || _peeked != null || _last != null) &&
          (s.hasError || s.connectionState != ConnectionState.done)) {
        if (s.hasError) {
          debugPrint('[Pointer] refresh failed: ${s.error}');
          // A gated screen keeps its writes off until a load completes: say
          // why, and offer the retry (once per failed load).
          if (widget.gated != null && !identical(_toldFailed, _f)) {
            _toldFailed = _f;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(
                    "Couldn't refresh: ${problem(s.error!)} Showing the last "
                    'saved copy; changes are off until it refreshes.',
                  ),
                  action: SnackBarAction(
                    label: 'Try again',
                    onPressed: _reload,
                  ),
                ),
              );
            });
          }
        }
        return _draw(
          context,
          _last ??
              (_cached ? _loadedCache[widget.cacheKey] as T : _peeked as T),
          true,
        );
      }
      if (s.hasError &&
          widget.serverOnly &&
          (widget.offline?.call() ?? !isOnline)) {
        return _framed(NoConnection(onRetry: _reload));
      }
      if (s.hasError) {
        // A rebuild (and FutureBuilder's own re-subscription) only happens
        // on the next frame, so ignore() keeps a synchronously-rejected
        // reload from being flagged as an unhandled Future error first.
        return _framed(
          Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Notice(text: TextSpan(text: problem(s.error!)), warning: true),
                const SizedBox(height: Space.sm),
                SizedBox(
                  height: Sizes.minTouch,
                  child: OutlinedButton(
                    onPressed: _reload,
                    child: const Text('Try again'),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      if (s.connectionState != ConnectionState.done) {
        return _framed(
          const Padding(
            padding: EdgeInsets.all(Space.xxl),
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      return _draw(context, s.data as T, false);
    },
  );
}
