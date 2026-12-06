import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

bool looksLikeSvgBytes(Uint8List bytes) {
  if (bytes.isEmpty) return false;
  final headLen = bytes.length < 512 ? bytes.length : 512;
  final head = utf8.decode(bytes.sublist(0, headLen), allowMalformed: true);
  return head.toLowerCase().contains('<svg');
}

/// Parses the main QR matrix path (or rect grid) out of backend SVG bytes.
ui.Path? extractSelfEnrollmentQrPath(Uint8List svgBytes) {
  if (!looksLikeSvgBytes(svgBytes)) return null;
  final svg = utf8.decode(svgBytes, allowMalformed: true);
  final path = _extractQrPathFromSvg(svg);
  if (path == null) return null;
  final bounds = path.getBounds();
  if (bounds.isEmpty || bounds.width <= 0 || bounds.height <= 0) return null;
  return path;
}

/// Converts a backend SVG QR code into a crisp shareable PNG image (QR card
/// or branded GymAtlas Desk Poster) so iOS/Android native share sheets treat it
/// as a true previewable & savable image.
Future<Uint8List?> renderSelfEnrollmentQrPng({
  required Uint8List svgBytes,
  required bool poster,
  required String title,
  required String subtitle,
}) async {
  final qrPath = extractSelfEnrollmentQrPath(svgBytes);
  if (qrPath == null) return null;
  final bounds = qrPath.getBounds();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  if (poster) {
    _paintPoster(canvas, qrPath, bounds, title: title, subtitle: subtitle);
    final picture = recorder.endRecording();
    final image = await picture.toImage(1080, 1350);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  _paintQrCard(canvas, qrPath, bounds, title: title, subtitle: subtitle);
  final picture = recorder.endRecording();
  final image = await picture.toImage(960, 1080);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data?.buffer.asUint8List();
}

/// Vector CustomPainter for sharp, instant on-screen QR matrix rendering.
class SelfEnrollmentQrPainter extends CustomPainter {
  SelfEnrollmentQrPainter({
    required this.qrPath,
    this.foregroundColor = const Color(0xFF1E2987),
    this.padding = 16,
  });

  final ui.Path qrPath;
  final Color foregroundColor;
  final double padding;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = qrPath.getBounds();
    if (bounds.isEmpty || bounds.width <= 0 || bounds.height <= 0) return;
    final availableW = (size.width - padding * 2).clamp(1.0, size.width);
    final availableH = (size.height - padding * 2).clamp(1.0, size.height);
    final targetRect = Rect.fromLTWH(
      (size.width - availableW) / 2,
      (size.height - availableH) / 2,
      availableW,
      availableH,
    );
    _drawNormalizedPath(canvas, qrPath, bounds, targetRect, foregroundColor);
  }

  @override
  bool shouldRepaint(covariant SelfEnrollmentQrPainter oldDelegate) =>
      oldDelegate.qrPath != qrPath ||
      oldDelegate.foregroundColor != foregroundColor ||
      oldDelegate.padding != padding;
}

void _paintQrCard(
  Canvas canvas,
  ui.Path qrPath,
  Rect bounds, {
  required String title,
  required String subtitle,
}) {
  const width = 960.0;
  const height = 1080.0;

  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, height),
    Paint()..color = const Color(0xFFF6F8FC),
  );

  final cardRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(44, 44, width - 88, height - 88),
    const Radius.circular(44),
  );
  canvas.drawRRect(cardRect, Paint()..color = const Color(0xFFFFFFFF));
  canvas.drawRRect(
    cardRect,
    Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );

  const qrTargetRect = Rect.fromLTWH(130, 110, 700, 700);
  _drawNormalizedPath(
    canvas,
    qrPath,
    bounds,
    qrTargetRect,
    const Color(0xFF1E2987),
  );

  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: title.isEmpty ? 'Member Self-Enrollment' : title,
    y: 858,
    maxWidth: 780,
    style: const TextStyle(
      color: Color(0xFF0F172A),
      fontSize: 34,
      fontWeight: FontWeight.w800,
    ),
    maxLines: 1,
  );
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: subtitle.isEmpty ? 'Scan QR to enroll with GymAtlas' : subtitle,
    y: 912,
    maxWidth: 780,
    style: const TextStyle(
      color: Color(0xFF475569),
      fontSize: 24,
      fontWeight: FontWeight.w500,
    ),
    maxLines: 2,
  );
}

void _paintPoster(
  Canvas canvas,
  ui.Path qrPath,
  Rect bounds, {
  required String title,
  required String subtitle,
}) {
  const width = 1080.0;
  const height = 1350.0;

  // Deep slate-navy to Royal Blue backdrop
  const bgRect = Rect.fromLTWH(0, 0, width, height);
  canvas.drawRect(
    bgRect,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(width, height),
        const [
          Color(0xFF0F172A),
          Color(0xFF1E2987),
          Color(0xFF3641F5),
        ],
        const [0.0, 0.52, 1.0],
      ),
  );

  // Soft Royal Blue radial glow behind top-right & QR focal card
  canvas.drawCircle(
    const Offset(910, 180),
    360,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(910, 180),
        360,
        const [Color(0x55465FFF), Color(0x00465FFF)],
      ),
  );
  canvas.drawCircle(
    const Offset(540, 740),
    440,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(540, 740),
        440,
        const [Color(0x44818CF8), Color(0x00818CF8)],
      ),
  );

  // Subtle architectural corner rings
  for (final radius in const [150.0, 230.0, 310.0]) {
    canvas.drawCircle(
      const Offset(980, 140),
      radius,
      Paint()
        ..color = const Color(0x16FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  // Top brand + eyebrow badge
  final topBadge = RRect.fromRectAndRadius(
    const Rect.fromLTWH(310, 68, 460, 54),
    const Radius.circular(999),
  );
  canvas.drawRRect(topBadge, Paint()..color = const Color(0x24FFFFFF));
  canvas.drawRRect(
    topBadge,
    Paint()
      ..color = const Color(0x3DFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: 'GYMATLAS  ·  WALK-IN ENROLLMENT',
    y: 83,
    maxWidth: 440,
    style: const TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 20,
      fontWeight: FontWeight.w800,
      letterSpacing: 2.2,
    ),
    maxLines: 1,
  );

  // Gym name & branch subtitle
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: title.isEmpty ? 'Join Our Gym' : title,
    y: 146,
    maxWidth: 920,
    style: const TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 56,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.0,
    ),
    maxLines: 1,
  );
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: subtitle.isEmpty
        ? 'Scan to register in under 60 seconds'
        : '$subtitle  ·  Scan to register in seconds',
    y: 222,
    maxWidth: 900,
    style: const TextStyle(
      color: Color(0xD9FFFFFF),
      fontSize: 26,
      fontWeight: FontWeight.w500,
    ),
    maxLines: 1,
  );

  // Elevated floating white QR card
  final cardRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(130, 304, 820, 864),
    const Radius.circular(52),
  );
  canvas.drawRRect(
    cardRect.shift(const Offset(0, 24)),
    Paint()
      ..color = const Color(0x55060B2E)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 32),
  );
  canvas.drawRRect(cardRect, Paint()..color = const Color(0xFFFFFFFF));

  // Inner soft frame & corner viewfinder brackets around the QR
  final qrBox = RRect.fromRectAndRadius(
    const Rect.fromLTWH(196, 368, 688, 640),
    const Radius.circular(36),
  );
  canvas.drawRRect(qrBox, Paint()..color = const Color(0xFFF8FAFC));
  canvas.drawRRect(
    qrBox,
    Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );

  const qrTargetRect = Rect.fromLTWH(246, 396, 588, 588);
  _drawNormalizedPath(
    canvas,
    qrPath,
    bounds,
    qrTargetRect,
    const Color(0xFF141D6B),
  );

  // Royal Blue corner scanner brackets inside qrBox
  _drawCornerBrackets(
    canvas,
    const Rect.fromLTWH(222, 384, 636, 608),
    color: const Color(0xFF465FFF),
    armLength: 38,
    strokeWidth: 6,
  );

  // 3-step guide strip along bottom of white card
  final stepChipRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(196, 1038, 688, 86),
    const Radius.circular(24),
  );
  canvas.drawRRect(stepChipRect, Paint()..color = const Color(0xFFF1F5FF));
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: '1. Scan QR    ·    2. Fill profile    ·    3. Start training',
    y: 1068,
    maxWidth: 640,
    style: const TextStyle(
      color: Color(0xFF1E2987),
      fontSize: 23,
      fontWeight: FontWeight.w700,
    ),
    maxLines: 1,
  );

  // Bottom poster CTA + attribution
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: 'Open your camera and point at the code above',
    y: 1216,
    maxWidth: 920,
    style: const TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 28,
      fontWeight: FontWeight.w700,
    ),
    maxLines: 1,
  );
  _drawCenteredText(
    canvas,
    canvasWidth: width,
    text: 'Secure walk-in registration  ·  Powered by GymAtlas',
    y: 1266,
    maxWidth: 920,
    style: const TextStyle(
      color: Color(0xB3FFFFFF),
      fontSize: 21,
      fontWeight: FontWeight.w500,
    ),
    maxLines: 1,
  );
}

void _drawCornerBrackets(
  Canvas canvas,
  Rect rect, {
  required Color color,
  required double armLength,
  required double strokeWidth,
}) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round;

  // Top-left
  canvas.drawLine(
    Offset(rect.left, rect.top + armLength),
    Offset(rect.left, rect.top),
    paint,
  );
  canvas.drawLine(
    Offset(rect.left, rect.top),
    Offset(rect.left + armLength, rect.top),
    paint,
  );
  // Top-right
  canvas.drawLine(
    Offset(rect.right - armLength, rect.top),
    Offset(rect.right, rect.top),
    paint,
  );
  canvas.drawLine(
    Offset(rect.right, rect.top),
    Offset(rect.right, rect.top + armLength),
    paint,
  );
  // Bottom-left
  canvas.drawLine(
    Offset(rect.left, rect.bottom - armLength),
    Offset(rect.left, rect.bottom),
    paint,
  );
  canvas.drawLine(
    Offset(rect.left, rect.bottom),
    Offset(rect.left + armLength, rect.bottom),
    paint,
  );
  // Bottom-right
  canvas.drawLine(
    Offset(rect.right - armLength, rect.bottom),
    Offset(rect.right, rect.bottom),
    paint,
  );
  canvas.drawLine(
    Offset(rect.right, rect.bottom - armLength),
    Offset(rect.right, rect.bottom),
    paint,
  );
}

void _drawNormalizedPath(
  Canvas canvas,
  ui.Path path,
  Rect sourceBounds,
  Rect targetRect,
  Color color,
) {
  final scaleX = targetRect.width / sourceBounds.width;
  final scaleY = targetRect.height / sourceBounds.height;
  final scale = scaleX < scaleY ? scaleX : scaleY;
  final dx =
      targetRect.left +
      (targetRect.width - sourceBounds.width * scale) / 2 -
      sourceBounds.left * scale;
  final dy =
      targetRect.top +
      (targetRect.height - sourceBounds.height * scale) / 2 -
      sourceBounds.top * scale;

  canvas.save();
  canvas.translate(dx, dy);
  canvas.scale(scale, scale);
  canvas.drawPath(path, Paint()..color = color);
  canvas.restore();
}

void _drawCenteredText(
  Canvas canvas, {
  required double canvasWidth,
  required String text,
  required double y,
  required double maxWidth,
  required TextStyle style,
  int maxLines = 1,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: TextAlign.center,
    textDirection: ui.TextDirection.ltr,
    maxLines: maxLines,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  painter.paint(canvas, Offset((canvasWidth - painter.width) / 2, y));
}

ui.Path? _extractQrPathFromSvg(String svg) {
  final pathAttrRegex = RegExp(r'<path\b[^>]*\bd="([^"]+)"', caseSensitive: false);
  String? bestData;
  for (final match in pathAttrRegex.allMatches(svg)) {
    final d = match.group(1) ?? '';
    if (bestData == null || d.length > bestData.length) {
      bestData = d;
    }
  }
  if (bestData != null && bestData.trim().isNotEmpty) {
    final parsed = _parseSvgRectilinearPath(bestData);
    if (!parsed.getBounds().isEmpty) return parsed;
  }

  final rectRegex = RegExp(
    r'<rect\b[^>]*x="([^"]+)"[^>]*y="([^"]+)"[^>]*width="([^"]+)"[^>]*height="([^"]+)"',
    caseSensitive: false,
  );
  final rectPath = ui.Path();
  var count = 0;
  for (final match in rectRegex.allMatches(svg)) {
    final x = double.tryParse(match.group(1) ?? '');
    final y = double.tryParse(match.group(2) ?? '');
    final w = double.tryParse(match.group(3) ?? '');
    final h = double.tryParse(match.group(4) ?? '');
    if (x == null || y == null || w == null || h == null) continue;
    if (w <= 0 || h <= 0 || (x == 0 && y == 0 && w >= 400 && h >= 400)) {
      continue;
    }
    rectPath.addRect(Rect.fromLTWH(x, y, w, h));
    count++;
  }
  return count > 0 ? rectPath : null;
}

ui.Path _parseSvgRectilinearPath(String data) {
  final tokenRegex = RegExp(r'[MLHVZmlhvz]|-?\d+(?:\.\d+)?');
  final tokens = tokenRegex.allMatches(data).map((m) => m.group(0)!).toList();
  final path = ui.Path()..fillType = PathFillType.nonZero;

  var i = 0;
  var cmd = '';
  var curX = 0.0;
  var curY = 0.0;
  var startX = 0.0;
  var startY = 0.0;

  bool isCommand(String token) =>
      token.length == 1 && 'MLHVZmlhvz'.contains(token);

  double? nextNumber() {
    if (i >= tokens.length || isCommand(tokens[i])) return null;
    final val = double.tryParse(tokens[i]);
    if (val != null) i++;
    return val;
  }

  while (i < tokens.length) {
    if (isCommand(tokens[i])) {
      cmd = tokens[i++];
      if (cmd == 'Z' || cmd == 'z') {
        path.close();
        curX = startX;
        curY = startY;
        continue;
      }
    }
    if (cmd.isEmpty) break;

    switch (cmd) {
      case 'M':
        final x = nextNumber();
        final y = nextNumber();
        if (x == null || y == null) break;
        curX = x;
        curY = y;
        startX = curX;
        startY = curY;
        path.moveTo(curX, curY);
        cmd = 'L';
        break;
      case 'm':
        final dx = nextNumber();
        final dy = nextNumber();
        if (dx == null || dy == null) break;
        curX += dx;
        curY += dy;
        startX = curX;
        startY = curY;
        path.moveTo(curX, curY);
        cmd = 'l';
        break;
      case 'L':
        final x = nextNumber();
        final y = nextNumber();
        if (x == null || y == null) break;
        curX = x;
        curY = y;
        path.lineTo(curX, curY);
        break;
      case 'l':
        final dx = nextNumber();
        final dy = nextNumber();
        if (dx == null || dy == null) break;
        curX += dx;
        curY += dy;
        path.lineTo(curX, curY);
        break;
      case 'H':
        final x = nextNumber();
        if (x == null) break;
        curX = x;
        path.lineTo(curX, curY);
        break;
      case 'h':
        final dx = nextNumber();
        if (dx == null) break;
        curX += dx;
        path.lineTo(curX, curY);
        break;
      case 'V':
        final y = nextNumber();
        if (y == null) break;
        curY = y;
        path.lineTo(curX, curY);
        break;
      case 'v':
        final dy = nextNumber();
        if (dy == null) break;
        curY += dy;
        path.lineTo(curX, curY);
        break;
      default:
        i++;
    }
  }
  return path;
}
