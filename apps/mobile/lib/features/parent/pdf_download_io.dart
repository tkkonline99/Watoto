import 'dart:io';
import 'dart:typed_data';

/// Saves [bytes] as a temporary PDF file on IO platforms and returns the path.
Future<String> saveOrDownloadPdf({
  required Uint8List bytes,
  required String filename,
}) async {
  final file = File('${Directory.systemTemp.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
