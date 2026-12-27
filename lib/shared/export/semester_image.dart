// Contains code from CGPA_Calculator by Srijen Raja (Apache License 2.0),
// modified by Siddharth Mishra. See NOTICE.
import 'dart:ui' as ui;
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Downloads [bytes] as the PNG [filename].
void saveImageWeb(Uint8List bytes, String filename) =>
    downloadBytes(bytes, filename, 'image/png');

/// Renders the semester summary card to a PNG and downloads it, returning
/// a confirmation message.
Future<String> saveDataAsImage(
  List<Map<String, dynamic>> data, {
  required String semester,
  required double thisSemCredits,
  required double totalCredits,
  required double gpa,
  required double cgpa,
  required bool isOffshoot,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  final double scale = 4.0;
  final double width = 700 * scale;
  final double headerHeight = 56 * scale;
  final double rowHeight = 40 * scale;
  final int numberOfRows = data.length;

  // Height reserved for summary info on top
  final double infoHeight = 150 * scale;
  final double height = infoHeight + headerHeight + numberOfRows * rowHeight;
  final double borderRadius = 16 * scale;
  final List<double> colWidths = [100 * scale, 400 * scale, 70 * scale];

  // Shadow for card
  final shadowPaint =
      Paint()
        ..color = Color(0x11000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 12 * scale);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(
        14 * scale,
        18 * scale,
        width - 28 * scale,
        height + 42 * scale,
      ),
      Radius.circular(borderRadius),
    ),
    shadowPaint,
  );

  // Card background
  final cardPaint = Paint()..color = Color(0xFFF4F7FA);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, height - 2),
      Radius.circular(borderRadius),
    ),
    cardPaint,
  );

  // Draw top info background
  final infoBackgroundPaint = Paint()..color = Color(0xFFF3E8FE);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, infoHeight),
      Radius.circular(borderRadius),
    ),
    infoBackgroundPaint,
  );

  // Text painter for drawing text
  final textPainter = TextPainter(
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.left,
  );

  // Function to draw summary text lines with vertical spacing
  double yOffset = 20 * scale;
  double xOffset = 20 * scale;
  void drawInfoText(String text, double y, double x) {
    textPainter.text = TextSpan(
      text: text,
      style: TextStyle(
        fontSize: 26 * scale,
        color: Color(0xFF2D3E50),
        fontWeight: FontWeight.w600,
      ),
    );
    textPainter.layout();
    textPainter.paint(canvas, Offset(x, y));
  }

  // Draw the additional details on top
  yOffset = width * 0.45;
  if (isOffshoot) {
    drawInfoText("Minor", xOffset, yOffset);
    yOffset = 25 * scale;
    xOffset += 42 * scale;
    drawInfoText("Offshoot: ${gpa.toStringAsFixed(2)}", xOffset, yOffset);
    yOffset = width * 0.82 - 40 * scale;
    yOffset = 25 * scale;
    xOffset += 42 * scale;
    drawInfoText("Credits: $thisSemCredits", xOffset, yOffset);
    yOffset = width * 0.82 - 40 * scale;
  } else {
    drawInfoText("Semester: $semester", xOffset, yOffset);
    yOffset = 25 * scale;
    xOffset += 42 * scale;
    drawInfoText("SGPA: ${gpa.toStringAsFixed(2)}", xOffset, yOffset);
    yOffset = width * 0.82 - 40 * scale;
    drawInfoText("CGPA: ${cgpa.toStringAsFixed(2)}", xOffset, yOffset);
    yOffset = 25 * scale;
    xOffset += 42 * scale;
    drawInfoText("Credits: $thisSemCredits", xOffset, yOffset);
    yOffset = width * 0.82 - 40 * scale;
    drawInfoText("Credits: $totalCredits", xOffset, yOffset);
  }

  // Draw header gradient bar below info section
  final headerGradient =
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(3, infoHeight + 3),
          Offset(width - 8, infoHeight + 3),
          [Color(0xB3C51499), Color(0xB34B02B0)],
        );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(5, infoHeight + 8, width - 10, headerHeight - 16),
      Radius.circular(borderRadius),
    ),
    headerGradient,
  );

  // Draw header text
  double x = 0, y = infoHeight;
  final headers = ['Credits', 'Course', 'Grade'];
  for (int i = 0; i < headers.length; i++) {
    textPainter.text = TextSpan(
      text: headers[i],
      style: TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 21 * scale,
        color: Color(0xFFFFFFFF),
        letterSpacing: 1.35 * scale,
      ),
    );
    textPainter.layout(minWidth: colWidths[i], maxWidth: colWidths[i]);
    textPainter.paint(
      canvas,
      Offset(x + 25 * scale, y + (headerHeight - textPainter.height) / 2),
    );
    x += colWidths[i];
  }

  y += headerHeight;
  for (int rowIdx = 0; rowIdx < data.length; rowIdx++) {
    var row = data[rowIdx];
    x = 0;
    final bool even = rowIdx % 2 == 0;

    final rowPaint =
        Paint()..color = even ? Color(0xFFFFFFFF) : Color(0xFFE9DFEF);
    canvas.drawRect(Rect.fromLTWH(0, y, width, rowHeight), rowPaint);

    final borderPaint =
        Paint()
          ..color = Color(0xFFC7C6C6)
          ..strokeWidth = 2.0 * scale;
    canvas.drawLine(Offset(0, y), Offset(width, y), borderPaint);

    final cellTexts = [
      row['credits'].toString(),
      row['name'],
      (row['grade'] > -4 || row['grade'] == -6 || row['grade'] == -7)
          ? gradecalc(row['grade'])
          : "", // :  (row['grade'] == -2) ? "GD":"CLR",
    ];
    for (int i = 0; i < cellTexts.length; i++) {
      textPainter.text = TextSpan(
        text: cellTexts[i].toString(),
        style: TextStyle(
          fontWeight: FontWeight.normal,
          fontSize: 19 * scale,
          color: Color(0xFF34495E),
        ),
      );
      textPainter.layout(minWidth: colWidths[i], maxWidth: colWidths[i]);
      textPainter.paint(
        canvas,
        Offset(x + 25 * scale, y + (rowHeight - textPainter.height) / 2),
      );
      if (i < cellTexts.length - 1) {
        canvas.drawLine(
          Offset(x + colWidths[i], y + 7 * scale),
          Offset(x + colWidths[i], y + rowHeight - 7 * scale),
          borderPaint,
        );
      }
      x += colWidths[i];
    }
    y += rowHeight;
  }

  final headerBorderPaint =
      Paint()
        ..color = Color(0xFFB6C2CD)
        ..strokeWidth = 3.0 * scale;
  canvas.drawLine(
    Offset(0, infoHeight + headerHeight),
    Offset(width, infoHeight + headerHeight),
    headerBorderPaint,
  );

  // End recording, create image, and save as before
  final picture = recorder.endRecording();
  final img = await picture.toImage(width.toInt(), height.toInt());
  final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
  final pngBytes = byteData!.buffer.asUint8List();
  saveImageWeb(pngBytes, "Gradesheet.png");
  TelemetryFunnels.gradesheetImageSaved();
  return "Saved as Image";
}
