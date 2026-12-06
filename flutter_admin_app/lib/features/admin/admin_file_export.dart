import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Rect? _resolveShareOrigin(BuildContext? context, Rect? explicitOrigin) {
  if (explicitOrigin != null && !explicitOrigin.isEmpty) {
    return explicitOrigin;
  }
  if (context != null && context.mounted) {
    final renderObject = context.findRenderObject();
    if (renderObject is RenderBox &&
        renderObject.hasSize &&
        !renderObject.size.isEmpty) {
      final offset = renderObject.localToGlobal(Offset.zero);
      final rect = offset & renderObject.size;
      if (!rect.isEmpty) return rect;
    }
  }
  if (Platform.isIOS || Platform.isMacOS) {
    return const Rect.fromLTWH(0, 0, 1, 1);
  }
  return null;
}

Future<void> shareAdminExport({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  BuildContext? context,
  Rect? sharePositionOrigin,
  String? subject,
  String? text,
}) async {
  final origin = _resolveShareOrigin(context, sharePositionOrigin);
  final safeName = fileName.replaceAll('/', '_').replaceAll('\\', '_');
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$safeName');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(file.path, mimeType: mimeType, name: safeName)],
    subject: subject,
    text: text,
    sharePositionOrigin: origin,
  );
}

Future<void> shareAdminText({
  required String text,
  String? subject,
  BuildContext? context,
  Rect? sharePositionOrigin,
}) async {
  await Share.share(
    text,
    subject: subject,
    sharePositionOrigin: _resolveShareOrigin(context, sharePositionOrigin),
  );
}
