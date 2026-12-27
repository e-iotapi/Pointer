/// Pure Dart models and checks for broadcast and inbox notices
/// (firestore/rules/17_notices.rules).
library;

/// What kind of notice this is.
enum NoticeKind { news, update, alert, request }

/// Display priority for a notice.
enum NoticePriority { normal, high }

/// Field caps matching `firestore/rules/17_notices.rules`.
const noticeTitleMax = 60;
const noticeBodyMax = 400;
const noticeButtonLabelMax = 24;
const noticeMaxButtons = 2;
const noticeMaxItems = 20;
const noticeMaxDays = 90;
const noticeUrlMax = 500;

/// Strict internal route pattern matching `btnOk` in `17_notices.rules`.
final _safeRouteRe = RegExp(r'^/([A-Za-z0-9_-][A-Za-z0-9/_-]{0,79})?$');

/// Strict HTTPS link pattern matching `btnOk` (`17_notices.rules`) and
/// `linkOk` (`15_resources.rules`).
final _safeUrlRe = RegExp(r'^https://[^/?#@\s]+[.][^/?#@\s]+([/?#].*)?$');

/// Valid broadcast notice map key (`k` in `17_notices.rules`).
final noticeKeyRe = RegExp(r'^[a-z0-9]{8,24}$');

/// Valid inbox document id (`id` in `17_notices.rules`).
final noticeInboxIdRe = RegExp(r'^[A-Za-z0-9_-]{8,36}$');

/// Valid department key for broadcast notices.
final noticeDeptRe = RegExp(r'^[A-Z]{2,5}$');

/// An optional action button on a notice: either an internal [route] or an
/// external https [url] (never both).
class NoticeButton {
  const NoticeButton({required this.label, this.route, this.url});

  final String label;
  final String? route;
  final String? url;

  /// Firestore/cache map with only `'label'` and one of `'route'` or `'url'`.
  Map<String, Object?> toMap() => {
    'label': label,
    if (route != null) 'route': route else 'url': url,
  };

  /// Tolerant parser; returns `null` if invalid or rejected by [safeNoticeButton].
  static NoticeButton? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final label = raw['label'];
    final route = raw['route'];
    final url = raw['url'];
    if (label is! String) return null;
    return safeNoticeButton(
      NoticeButton(
        label: label.trim(),
        route: route is String ? route : null,
        url: url is String ? url : null,
      ),
    );
  }
}

/// Validates [b] against the same constraints as `btnOk` in `17_notices.rules`.
/// Returns `b` (trimmed label) when safe, else `null`.
NoticeButton? safeNoticeButton(NoticeButton? b) {
  if (b == null) return null;
  final label = b.label.trim();
  if (label.isEmpty || label.length > noticeButtonLabelMax) return null;
  final hasRoute = b.route != null;
  final hasUrl = b.url != null;
  if (hasRoute == hasUrl) return null;
  if (hasRoute) {
    final route = b.route!;
    if (!_safeRouteRe.hasMatch(route)) return null;
    return NoticeButton(label: label, route: route);
  }
  final url = b.url!;
  if (url.length > noticeUrlMax || !_safeUrlRe.hasMatch(url)) return null;
  return NoticeButton(label: label, url: url);
}

/// Who wrote a notice (`by: {email, name}` in `17_notices.rules`).
class NoticeAuthor {
  const NoticeAuthor({required this.email, this.name = ''});

  final String email;
  final String name;

  Map<String, String> toMap() => {'email': email, 'name': name};

  static NoticeAuthor fromMap(Object? raw) {
    if (raw is! Map) return const NoticeAuthor(email: '');
    return NoticeAuthor(
      email: raw['email'] is String ? raw['email'] as String : '',
      name: raw['name'] is String ? raw['name'] as String : '',
    );
  }
}

/// Tolerantly parses a Firestore Timestamp, Worker ISO-8601 string, [DateTime],
/// epoch ms [num], or `{seconds/_seconds}` map into a UTC [DateTime].
DateTime? parseNoticeDate(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v.toUtc();
  if (v is num) {
    return DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true);
  }
  if (v is String) {
    return DateTime.tryParse(v)?.toUtc();
  }
  if (v is Map) {
    final secs = v['seconds'] ?? v['_seconds'];
    if (secs is num) {
      final nanos = v['nanoseconds'] ?? v['_nanoseconds'];
      final ms =
          secs.toInt() * 1000 + (nanos is num ? nanos.toInt() ~/ 1000000 : 0);
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }
    return null;
  }
  try {
    final d = (v as dynamic).toDate();
    if (d is DateTime) return d.toUtc();
  } on Object {
    return null;
  }
  return null;
}

/// One broadcast or personal inbox notice.
///
/// Named `NoticeItem` (not `Notice`) to avoid colliding with the existing
/// inline amber banner widget `lib/shared/widgets/notice.dart`.
class NoticeItem {
  const NoticeItem({
    required this.id,
    required this.title,
    required this.body,
    this.dept,
    this.kind = NoticeKind.news,
    this.prio = NoticePriority.normal,
    this.buttons = const [],
    this.by = const NoticeAuthor(email: ''),
    this.at,
    this.until,
    this.ref,
    this.fromInbox = false,
    this.campus,
  });

  final String id;
  final String title;
  final String body;
  final String? dept;
  final NoticeKind kind;
  final NoticePriority prio;
  final List<NoticeButton> buttons;
  final NoticeAuthor by;
  final DateTime? at;
  final DateTime? until;
  final String? ref;
  final bool fromInbox;
  final String? campus;

  /// Tolerant parser for Firestore docs, Worker JSON, and cached maps.
  /// Returns `null` if [raw] is not a map or has an empty title.
  static NoticeItem? fromMap(
    String id,
    Object? raw, {
    bool? fromInbox,
    String? campus,
  }) {
    if (id.isEmpty || raw is! Map) return null;
    final title = raw['title'];
    if (title is! String || title.trim().isEmpty) return null;
    final body = raw['body'] is String ? raw['body'] as String : '';
    final kindRaw = raw['kind'];
    final kind = NoticeKind.values.firstWhere(
      (k) => k.name == kindRaw,
      orElse: () => NoticeKind.news,
    );
    final prioRaw = raw['prio'];
    final prio = NoticePriority.values.firstWhere(
      (p) => p.name == prioRaw,
      orElse: () => NoticePriority.normal,
    );
    final btnsRaw = raw['btn'];
    final buttons = <NoticeButton>[];
    if (btnsRaw is List) {
      for (final b in btnsRaw) {
        final safe = NoticeButton.fromMap(b);
        if (safe != null) buttons.add(safe);
        if (buttons.length >= noticeMaxButtons) break;
      }
    }
    final isInbox =
        fromInbox ?? (raw['fromInbox'] == true || kind == NoticeKind.request);
    final dept = raw['dept'] is String ? raw['dept'] as String : null;
    final ref = raw['ref'] is String ? raw['ref'] as String : null;
    final savedCampus =
        campus ?? (raw['campus'] is String ? raw['campus'] as String : null);
    return NoticeItem(
      id: id,
      title: title.trim(),
      body: body,
      dept: dept,
      kind: kind,
      prio: prio,
      buttons: List.unmodifiable(buttons),
      by: NoticeAuthor.fromMap(raw['by']),
      at: parseNoticeDate(raw['at']),
      until: parseNoticeDate(raw['until']),
      ref: ref,
      fromInbox: isInbox,
      campus: savedCampus,
    );
  }

  /// JSON-safe map for `sharedCache`.
  Map<String, Object?> toMap() => {
    'title': title,
    'body': body,
    if (dept != null) 'dept': dept,
    'kind': kind.name,
    'prio': prio.name,
    if (buttons.isNotEmpty) 'btn': [for (final b in buttons) b.toMap()],
    'by': by.toMap(),
    if (at != null) 'at': at!.millisecondsSinceEpoch,
    if (until != null) 'until': until!.millisecondsSinceEpoch,
    if (ref != null) 'ref': ref,
    if (fromInbox) 'fromInbox': true,
    if (campus != null) 'campus': campus,
  };

  /// Whether [now] is at or after [until].
  bool isExpired({DateTime? now}) {
    final u = until;
    if (u == null) return false;
    return !u.isAfter((now ?? DateTime.now()).toUtc());
  }
}

/// Whether [notice] should be shown to a student on [campus] holding
/// [userDepts] (dual-degree aware: `'all'` or any department in [userDepts]).
/// Expired notices (`until <= now`) are always hidden.
bool showsNotice(
  NoticeItem notice,
  String campus,
  Iterable<String> userDepts, {
  DateTime? now,
}) {
  if (notice.isExpired(now: now)) return false;
  if (notice.fromInbox || notice.kind == NoticeKind.request) return true;
  if (notice.campus != null && notice.campus != campus) return false;
  final dept = notice.dept;
  if (dept == null || dept == 'all') return true;
  for (final d in userDepts) {
    if (d == dept) return true;
  }
  return false;
}
