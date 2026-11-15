import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Browser Web Speech API recognizer (`SpeechRecognition` /
/// `webkitSpeechRecognition`) with graceful null fallback when unavailable.
class SpeechRecognizerHandle {
  JSObject? _rec;

  Future<String?> listenOnce({required String langCode}) async {
    final ctor = globalContext.getProperty('SpeechRecognition'.toJS) ??
        globalContext.getProperty('webkitSpeechRecognition'.toJS);
    if (ctor == null || ctor.isUndefinedOrNull) return null;

    final completer = Completer<String?>();
    try {
      final rec = (ctor as JSFunction).callAsConstructor<JSObject>();
      _rec = rec;
      rec.setProperty(
        'lang'.toJS,
        (switch (langCode) {
          'fr' => 'fr-FR',
          'sw' => 'sw-KE',
          _ => 'en-US',
        })
            .toJS,
      );
      rec.setProperty('interimResults'.toJS, false.toJS);
      rec.setProperty('maxAlternatives'.toJS, 1.toJS);

      rec.setProperty(
        'onresult'.toJS,
        ((JSObject event) {
          try {
            final results = event.getProperty('results'.toJS) as JSObject?;
            final first = results?.getProperty('0'.toJS) as JSObject?;
            final alt = first?.getProperty('0'.toJS) as JSObject?;
            final transcript =
                (alt?.getProperty('transcript'.toJS) as JSString?)?.toDart;
            if (!completer.isCompleted) completer.complete(transcript);
          } catch (_) {
            if (!completer.isCompleted) completer.complete(null);
          }
        }).toJS,
      );

      rec.setProperty(
        'onerror'.toJS,
        ((JSAny _) {
          if (!completer.isCompleted) completer.complete(null);
        }).toJS,
      );

      rec.setProperty(
        'onend'.toJS,
        (() {
          if (!completer.isCompleted) completer.complete(null);
        }).toJS,
      );

      rec.callMethod('start'.toJS);
      return await completer.future.timeout(
        const Duration(seconds: 7),
        onTimeout: () {
          stop();
          return null;
        },
      );
    } catch (_) {
      return null;
    }
  }

  void stop() {
    try {
      _rec?.callMethod('stop'.toJS);
    } catch (_) {}
    _rec = null;
  }
}
