/// Startup overlay host that waits briefly after the first frame, then shows
/// up to 3 unseen active notices once per app open.
library;

import 'dart:async';

import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_feed.dart';
import 'package:cgpa_calculator/core/notices/notice_store.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/core/sync/sync_diff.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/notice_popup.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// All department keys for the signed-in student (dual-degree aware).
Set<String> myNoticeDepts() => {
  for (final code in programmesOf(AppSettings.instance.discipline))
    if (departmentOfProgramme(code) case final d?) d,
};

/// Wraps [child] and presents up to 3 unseen active notices once per app open,
/// [delay] after the first frame (default 1.5 s). Barrier tap = Dismiss.
class NoticeHost extends StatefulWidget {
  const NoticeHost({
    super.key,
    required this.child,
    this.navigatorKey,
    this.delay = const Duration(milliseconds: 1500),
    this.loadNotices,
    this.onDismiss,
    this.onRoute,
    this.onUrl,
    this.enabled = true,
  });

  final Widget child;
  final GlobalKey<NavigatorState>? navigatorKey;
  final Duration delay;
  final Future<List<NoticeItem>> Function()? loadNotices;
  final Future<void> Function(String id)? onDismiss;
  final void Function(String route)? onRoute;
  final void Function(String url)? onUrl;
  final bool enabled;

  @override
  State<NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends State<NoticeHost> {
  Timer? _timer;
  bool _ran = false;

  @override
  void initState() {
    super.initState();
    Sync.hasConflictBackup.addListener(_onConflict);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onConflict());
    if (!widget.enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _ran) return;
      _ran = true;
      _timer = Timer(widget.delay, () => unawaited(_showPending()));
    });
  }

  @override
  void dispose() {
    Sync.hasConflictBackup.removeListener(_onConflict);
    _timer?.cancel();
    super.dispose();
  }

  /// SYNC-01: a pull replaced offline edits; say so and offer them back.
  void _onConflict() {
    if (!mounted || !Sync.hasConflictBackup.value) return;
    final ctx = widget.navigatorKey?.currentContext ?? context;
    ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
      SnackBar(
        content: const Text(
          'Newer changes synced from another device. Your offline edits '
          'were backed up.',
        ),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'Restore mine',
          onPressed: () => unawaited(_restore(ctx)),
        ),
      ),
    );
  }

  // The flag stays up after a swap (true to true), so _onConflict does not
  // fire again: this is the only bar the tap shows.
  Future<void> _restore(BuildContext ctx) async {
    // Say what it changes first (a backup that cannot be read goes on to the
    // bar below, which says so).
    final diff = Sync.conflictPreview();
    if (diff != null && !await _confirmRestore(ctx, diff)) return;
    final ok = await Sync.restoreConflictBackup();
    if (!mounted || !ctx.mounted) return;
    ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Restored your backup. Previous synced copy was kept as backup.'
              : 'Could not restore your backup. Your current data is '
                  'unchanged.',
        ),
      ),
    );
  }

  Future<bool> _confirmRestore(BuildContext ctx, SyncDiff diff) async {
    final go = await showDialog<bool>(
      context: ctx,
      builder: (c) {
        final p = AppPalette.of(c);
        return AppDialog(
          title: 'Restore your offline edits?',
          body:
              diff.isEmpty
                  ? 'They are the same as what you have now, so nothing changes.'
                  : 'On this device and in your account, this:',
          content:
              diff.isEmpty
                  ? null
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final line in diff.lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.xs),
                          child: Text(
                            line,
                            style: TypeScale.body.copyWith(color: p.text),
                          ),
                        ),
                    ],
                  ),
          actions: [
            DialogAction('Cancel', onTap: () => Navigator.pop(c, false)),
            DialogAction(
              'Restore',
              onTap: () => Navigator.pop(c, true),
              ink: true,
            ),
          ],
        );
      },
    );
    return go == true;
  }

  Future<List<NoticeItem>> _defaultLoad() async {
    final roles = roleStore;
    final campus = viewCampus();
    if (roles == null || campus == null) return const [];
    final store = NoticeStore.fromRoles(
      roles,
      idToken: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
    );
    final results = await Future.wait([
      store.inbox(),
      store.broadcast(campus),
    ]);
    return NoticeFeed.unseen(
      inbox: results[0],
      broadcast: results[1],
      campus: campus,
      userDepts: myNoticeDepts(),
      seen: NoticeFeed.seenIds(),
    );
  }

  NavigatorState? _navigator() {
    final fromKey = widget.navigatorKey?.currentState;
    if (fromKey != null) return fromKey;
    return Navigator.maybeOf(context);
  }

  Future<void> _showPending() async {
    if (!mounted) return;
    List<NoticeItem> items;
    try {
      items = await (widget.loadNotices ?? _defaultLoad)();
    } on Object {
      return;
    }
    if (!mounted || items.isEmpty) return;
    final toShow = items.take(noticePopupCap).toList();
    for (final notice in toShow) {
      if (!mounted) return;
      final nav = _navigator();
      final ctx = nav?.overlay?.context ?? (mounted ? context : null);
      if (nav == null || ctx == null || !ctx.mounted) return;
      final tapped = await showNoticePopup(
        ctx,
        notice: notice,
        navigator: nav,
      );
      await (widget.onDismiss?.call(notice.id) ??
          NoticeFeed.markSeen(notice.id));
      if (!mounted || tapped == null) continue;
      final safe = safeNoticeButton(tapped);
      if (safe == null) continue;
      if (safe.route != null) {
        widget.onRoute?.call(safe.route!);
      } else if (safe.url != null) {
        (widget.onUrl ?? openUrl)(safe.url!);
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
