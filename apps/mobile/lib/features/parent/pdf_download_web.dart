import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import '../../core/security/crypto_utils.dart';

/// Triggers a browser download of [bytes] as sanitized [filename] on Web.
Future<String> saveOrDownloadPdf({
  required Uint8List bytes,
  required String filename,
}) async {
  final safeName = sanitizePdfFilename(filename);
  try {
    final array = JSArray<JSAny?>()..add(bytes.toJS);
    final blobCtor = globalContext.getProperty('Blob'.toJS) as JSFunction;
    final options = JSObject()..setProperty('type'.toJS, 'application/pdf'.toJS);
    final blob = blobCtor.callAsConstructor<JSObject>(array, options);

    final urlObj = globalContext.getProperty('URL'.toJS) as JSObject;
    final url = urlObj.callMethod<JSString>('createObjectURL'.toJS, blob);

    final doc = globalContext.getProperty('document'.toJS) as JSObject;
    final anchor = doc.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
    anchor.setProperty('href'.toJS, url);
    anchor.setProperty('download'.toJS, safeName.toJS);
    anchor.callMethod('click'.toJS);
    urlObj.callMethod('revokeObjectURL'.toJS, url);
  } catch (_) {
    // Non-DOM or restricted context.
  }
  return safeName;
}
