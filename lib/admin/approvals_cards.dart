part of 'approvals.dart';

/// A board card (radius 20, 12 / 14 padding) holding its content.
class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: AppCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    ),
  );
}

/// The name, a muted line under it, and an optional tag at the right.
class _Head extends StatelessWidget {
  const _Head(this.title, this.sub, {this.tag, this.tone});
  final String title, sub;
  final String? tag;
  final GradeTone? tone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TypeScale.body.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TypeScale.caption.copyWith(
                  fontSize: 10.5,
                  height: 1.45,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (tag != null)
          Container(
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (tone ?? GradeTone(p.chipFill, p.icon)).fill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              tag!,
              style: TypeScale.label.copyWith(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: (tone ?? GradeTone(p.chipFill, p.icon)).text,
              ),
            ),
          ),
      ],
    );
  }
}

/// Two equal 42-tall pills: the refusal outlined, the approval in ink.
class _Duo extends StatelessWidget {
  const _Duo({
    required this.yes,
    required this.no,
    required this.onYes,
    required this.onNo,
    required this.off,
    this.yesOff = false,
  });
  final String yes, no;
  final VoidCallback onYes, onNo;
  final bool off, yesOff;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(String label, VoidCallback tap, bool ink) {
      final dim = off || (ink && yesOff);
      final a = dim ? .5 : 1.0;
      return Expanded(
        child: Material(
          color: (ink ? p.inverse : p.surface).withValues(alpha: a),
          shape: StadiumBorder(
            side:
                ink
                    ? BorderSide.none
                    : BorderSide(color: p.outline.withValues(alpha: a)),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: dim ? null : tap,
            child: SizedBox(
              height: 42,
              child: Center(
                child: Text(
                  label,
                  style: TypeScale.body.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: (ink ? p.onInverse : p.text).withValues(alpha: a),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      spacing: 8,
      children: [pill(yes, onYes, true), pill(no, onNo, false)],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(
    this.r, {
    required this.username,
    required this.off,
    required this.onApprove,
    required this.onDecline,
  });
  final ContributorRequest r;
  final String username;
  final bool off;
  final VoidCallback onApprove, onDecline;

  @override
  Widget build(BuildContext context) => _Card(
    children: [
      _Head(
        nameWithUsername(r.name, username).isEmpty
            ? r.email
            : nameWithUsername(r.name, username),
        '${r.email} · ${ago(DateTime.fromMillisecondsSinceEpoch(r.createdAt))}',
      ),
      _Duo(
        yes: 'Approve',
        no: 'Deny',
        onYes: onApprove,
        onNo: onDecline,
        off: off,
        yesOff: username.isEmpty,
      ),
      if (username.isEmpty)
        Text(
          'No username yet: they need to apply again.',
          style: TypeScale.caption.copyWith(
            color: AppPalette.of(context).textMuted,
          ),
        ),
    ],
  );
}

class _BatchCard extends StatelessWidget {
  const _BatchCard(
    this.b, {
    required this.shown,
    required this.off,
    required this.onApprove,
    required this.onReject,
  });
  final PendingBatch b;
  final List<({String id, String title, String url})> shown;
  final bool off;
  final VoidCallback onApprove, onReject;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final n = shown.length;
    final used = DateTime.now().millisecondsSinceEpoch - b.at;
    final left = ((contributorWindow.inMilliseconds - used) /
            Duration.millisecondsPerDay)
        .ceil()
        .clamp(0, 15);
    // ponytail: "urgent" is three days or fewer, a guess at the board's 2.
    final urgent = left <= 3;
    return _Card(
      children: [
        _Head(
          '${b.username.isEmpty ? noUsername : b.username} · $n ${n == 1 ? 'link' : 'links'}',
          '${b.dept} Department · $left ${left == 1 ? 'day' : 'days'} left',
          tag: urgent ? 'URGENT' : 'WAITING',
          tone: urgent ? p.rejectedTone : p.waitingTone,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in shown)
              InkWell(
                onTap: () => openUrl(l.url),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: Row(
                    spacing: 6,
                    children: [
                      Icon(Icons.link_rounded, size: 14, color: p.accent),
                      Expanded(
                        child: Text(
                          l.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TypeScale.body.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        _Duo(
          yes: 'Approve',
          no: 'Reject',
          onYes: onApprove,
          onNo: onReject,
          off: off,
        ),
      ],
    );
  }
}

class _ContributorRow extends StatelessWidget {
  const _ContributorRow(
    this.g, {
    required this.who,
    required this.off,
    required this.onRevoke,
  });
  final Grant g;
  final String who;
  final bool off;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final at = g.grantedAt;
    return _Card(
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _Head(
                who.isEmpty ? g.name : who,
                at == null ? '' : 'approved ${shortDay(at)}',
              ),
            ),
            Material(
              color: Colors.transparent,
              shape: StadiumBorder(
                side: BorderSide(
                  color: p.outline.withValues(alpha: off ? .5 : 1),
                ),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: off ? null : onRevoke,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Text(
                    'Revoke',
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.rejectedTone.text.withValues(
                        alpha: off ? .5 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RevokeDialog extends StatefulWidget {
  const _RevokeDialog(this.name);
  final String name;

  @override
  State<_RevokeDialog> createState() => _RevokeDialogState();
}

class _RevokeDialogState extends State<_RevokeDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppDialog(
      title: 'Revoke ${widget.name}?',
      body:
          'They can’t add or edit links any more. Links they published '
          'stay up, and their points stay. They can apply again.',
      content: TextField(
        controller: _reason,
        maxLength: 200,
        maxLines: 2,
        minLines: 1,
        style: appFieldStyle(p),
        cursorColor: p.text,
        decoration: appFieldDecoration(
          p,
          label: 'Reason (optional)',
          hint: 'Shared with them in their inbox',
        ),
      ),
      actions: [
        DialogAction('Keep contributor', onTap: () => Navigator.pop(context)),
        DialogAction(
          'Revoke',
          danger: true,
          onTap: () => Navigator.pop(context, _reason.text.trim()),
        ),
      ],
    );
  }
}
