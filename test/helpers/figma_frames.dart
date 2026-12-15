import 'dart:io';
import 'dart:math';
import 'dart:ui';

/// Tests set this to override `FIGMA_OUT`; the empty string means "off".
String? debugFigmaOut;

/// Where the screen tests write Figma trees (`FIGMA_OUT`); null writes none.
String? get figmaOut {
  final d = debugFigmaOut;
  if (d != null) return d.isEmpty ? null : d;
  final e = Platform.environment['FIGMA_OUT'];
  return e == null || e.isEmpty ? null : e;
}

/// The three device widths a Figma export draws, or null when not exporting.
/// Same record type as `framesFor` in fake_data.dart.
List<(String, Size, double)>? figmaFrames(double tall) =>
    figmaOut == null
        ? null
        : [
          ('390', Size(390, tall), 1),
          ('768', Size(768, max(tall, 1024)), 1),
          ('1440', Size(1440, max(tall, 900)), 1),
        ];
