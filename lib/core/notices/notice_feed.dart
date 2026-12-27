/// Unseen notice filtering and per-device state stored in the existing
/// `deviceBox` (no new Hive box is created).
library;

import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:hive_ce/hive.dart';

/// Maximum unseen notices shown as popups per app open.
const noticePopupCap = 3;

const _seenKey = 'notice.seen';
const _inboxAtKey = 'notice.inboxAt';
const _seenCap = 100;

/// Per-device key for the latest DO SQLite `inbox` counter announced by `LiveHeads`.
String inboxLiveKey(String email) => 'notice.inboxLive|$email';

/// Per-device key for the DO SQLite `inbox` counter whose items were last fetched.
String inboxCounterKey(String email) => 'notice.inboxCounter|$email';

Box? _defaultDeviceBox() =>
    Hive.isBoxOpen(deviceBoxName) ? Hive.box(deviceBoxName) : null;

/// Pure helpers and `deviceBox` persistence for the startup notice feed.
abstract final class NoticeFeed {
  /// Returns the set of notice IDs already dismissed/seen on this device.
  static Set<String> seenIds([Box? device]) {
    final raw = (device ?? _defaultDeviceBox())?.get(_seenKey);
    if (raw is! List) return <String>{};
    return {for (final x in raw) if (x is String && x.isNotEmpty) x};
  }

  /// Marks [id] as seen in `deviceBox` (keeping at most [_seenCap] entries).
  static Future<void> markSeen(String id, [Box? device]) =>
      markAllSeen([id], device);

  /// Marks [ids] as seen in `deviceBox` (keeping the newest [_seenCap] entries).
  static Future<void> markAllSeen(Iterable<String> ids, [Box? device]) async {
    final box = device ?? _defaultDeviceBox();
    if (box == null) return;
    final list = <String>[];
    final seen = <String>{};
    final existing = box.get(_seenKey);
    if (existing is List) {
      for (final x in existing) {
        if (x is String && x.isNotEmpty && seen.add(x)) list.add(x);
      }
    }
    var changed = false;
    for (final id in ids) {
      if (id.isNotEmpty && seen.add(id)) {
        list.add(id);
        changed = true;
      }
    }
    if (!changed) return;
    final trimmed =
        list.length > _seenCap ? list.sublist(list.length - _seenCap) : list;
    await box.put(_seenKey, trimmed);
  }

  /// Epoch ms of the last inbox check saved in `deviceBox`, or `null`.
  static int? inboxAt([Box? device]) {
    final v = (device ?? _defaultDeviceBox())?.get(_inboxAtKey);
    return v is int ? v : null;
  }

  /// Saves the epoch ms of the last inbox check in `deviceBox`.
  static Future<void> setInboxAt(int epochMs, [Box? device]) async {
    await (device ?? _defaultDeviceBox())?.put(_inboxAtKey, epochMs);
  }

  /// Latest DO SQLite `inbox` counter saved for [email].
  static int? liveInboxSeen(String email, [Box? device]) {
    final v = (device ?? _defaultDeviceBox())?.get(inboxLiveKey(email));
    return v is int ? v : null;
  }

  /// Saves the latest DO SQLite `inbox` counter for [email].
  static Future<void> setLiveInboxSeen(
    String email,
    int counter, [
    Box? device,
  ]) async {
    await (device ?? _defaultDeviceBox())?.put(inboxLiveKey(email), counter);
  }

  /// Marks DO SQLite `inbox` [counter] as both announced and fetched for
  /// [email] (called from `LiveHeads.saveInbox` after `onInbox` succeeds, or
  /// for the zero baseline).
  static Future<void> markInboxFetched(
    String email,
    int counter, [
    Box? device,
  ]) async {
    final box = device ?? _defaultDeviceBox();
    if (box == null) return;
    await box.putAll({
      inboxLiveKey(email): counter,
      inboxCounterKey(email): counter,
    });
  }

  /// Filters and orders unseen active notices for [campus] and [userDepts].
  ///
  /// Inbox notices come first (newest `at` first), followed by broadcast
  /// notices (newest `at` first). Returns at most [cap] items (default 3).
  static List<NoticeItem> unseen({
    required Iterable<NoticeItem> inbox,
    required Iterable<NoticeItem> broadcast,
    required String campus,
    required Iterable<String> userDepts,
    required Set<String> seen,
    DateTime? now,
    int cap = noticePopupCap,
  }) {
    if (cap <= 0) return const [];
    final picked = <String, NoticeItem>{};
    for (final n in inbox) {
      if (seen.contains(n.id)) continue;
      if (!showsNotice(n, campus, userDepts, now: now)) continue;
      picked[n.id] = n;
    }
    for (final n in broadcast) {
      if (seen.contains(n.id) || picked.containsKey(n.id)) continue;
      if (!showsNotice(n, campus, userDepts, now: now)) continue;
      picked[n.id] = n;
    }
    final sorted = picked.values.toList()..sort(_compareNotices);
    return sorted.length > cap ? sorted.sublist(0, cap) : sorted;
  }

  static int _compareNotices(NoticeItem a, NoticeItem b) {
    final aInbox = a.fromInbox || a.kind == NoticeKind.request;
    final bInbox = b.fromInbox || b.kind == NoticeKind.request;
    if (aInbox != bInbox) return aInbox ? -1 : 1;
    final aMs = a.at?.millisecondsSinceEpoch ?? -1;
    final bMs = b.at?.millisecondsSinceEpoch ?? -1;
    if (aMs != bMs) return bMs.compareTo(aMs);
    return a.id.compareTo(b.id);
  }
}
