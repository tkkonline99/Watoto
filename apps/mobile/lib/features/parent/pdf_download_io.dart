import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../core/security/crypto_utils.dart';

/// Saves [bytes] as an app-private PDF file on IO platforms with strict
/// basename sanitization (preventing `../` path traversal and avoiding shared
/// world-readable `/tmp` directories where possible).
Future<String> saveOrDownloadPdf({
  required Uint8List bytes,
  required String filename,
}) async {
  final safeName = sanitizePdfFilename(filename);
  Directory targetDir;
  try {
    targetDir = await getTemporaryDirectory();
  } on Object {
    targetDir = await Directory.systemTemp.createTemp('watoto_pdf_');
  }
  await targetDir.create(recursive: true);
  final file = File('${targetDir.path}${Platform.pathSeparator}$safeName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
