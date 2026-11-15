import 'dart:async';

import 'package:flutter/services.dart';

/// Native mobile speech recognizer bridge via [MethodChannel], with graceful
/// null fallback when no native handler is attached (tests/desktop).
class SpeechRecognizerHandle {
  static const _channel = MethodChannel('com.watoto/speech');

  Future<String?> listenOnce({required String langCode}) async {
    try {
      return await _channel.invokeMethod<String>(
        'listenOnce',
        {'lang': langCode},
      );
    } catch (_) {
      return null;
    }
  }

  void stop() {
    unawaited(
      _channel.invokeMethod<void>('stop').then<void>((_) {}, onError: (_) {}),
    );
  }
}
