import 'package:cgpa_calculator/shared/theme/style.dart';
import 'dart:async';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/platform/online.dart';
import 'package:flutter/material.dart';

part 'offline_strip.style.g.dart';

/// Shown only while offline: says plainly that work is saved locally and
/// whether anything is waiting to sync. Offline already works; this only
/// surfaces it.
class OfflineStrip extends StatefulWidget {
  const OfflineStrip({super.key, this.pending, this.forceOffline = false});

  /// Whether local changes wait to sync; null leaves it unsaid.
  final bool Function()? pending;

  /// For tests and previews.
  final bool forceOffline;

  @override
  State<OfflineStrip> createState() => _OfflineStripState();
}

class _OfflineStripState extends State<OfflineStrip> {
  late bool _online = isOnline;
  StreamSubscription<bool>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = onlineChanges.listen((v) => setState(() => _online = v));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_online && !widget.forceOffline) return const SizedBox.shrink();
    final p = AppPalette.of(context);
    final tone = p.gradeTone('C');
    final waiting = widget.pending?.call() ?? false;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: OfflineStripStyle.padding,
        decoration: BoxDecoration(
          color: OfflineStripStyle.fill(p),
          border: Border.all(color: OfflineStripStyle.stroke(p)),
          borderRadius: BorderRadius.circular(OfflineStripStyle.radius),
        ),
        child: Row(
          children: [
            Container(
              width: OfflineStripStyle.iconTileSize,
              height: OfflineStripStyle.iconTileSize,
              decoration: BoxDecoration(
                color: tone.fill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                size: OfflineStripStyle.iconSize,
                color: tone.text,
              ),
            ),
            const SizedBox(width: OfflineStripStyle.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Working offline',
                    style: OfflineStripStyle.title(
                      AppStyle.of(context),
                    ).copyWith(color: OfflineStripStyle.titleInk(p)),
                  ),
                  Text(
                    'Everything is saved on this device'
                    '${waiting ? ' · changes will sync when you reconnect' : ''}',
                    style: OfflineStripStyle.subtitle(
                      AppStyle.of(context),
                    ).copyWith(color: OfflineStripStyle.subtitleInk(p)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
