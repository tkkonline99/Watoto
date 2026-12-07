import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Web SFX backend: a plain HTMLAudioElement. The audioplayers web plugin's
/// global event channel throws MissingPluginException in release builds, so
/// on web we play the bundled WAVs directly — the browser caches them after
/// the first play. Bundle assets are served under `assets/<asset-key>`.
class SfxBackend {
  web.HTMLAudioElement? _el;
  Completer<void>? _voCompleter;

  Future<void> play(String asset, double volume) async {
    _el?.pause();
    // [asset] is the key relative to the bundle's assets/ dir (matching the
    // io backend's AssetSource); the engine serves the whole bundle under a
    // second assets/ prefix, hence the doubled path.
    final el = web.HTMLAudioElement()
      ..src = 'assets/assets/$asset'
      ..volume = volume;
    _el = el;
    el.play();
  }

  Future<void> playVoAsset(String asset, double volume) async {
    final prev = _voCompleter;
    if (prev != null && !prev.isCompleted) prev.complete();
    _el?.pause();
    final completer = Completer<void>();
    _voCompleter = completer;
    void finish() {
      if (!completer.isCompleted) completer.complete();
    }

    final el = web.HTMLAudioElement()
      ..src = 'assets/assets/$asset'
      ..volume = volume
      ..onended = ((web.Event _) => finish()).toJS
      ..onerror = ((JSAny? _) => finish()).toJS;
    _el = el;
    el.play();
    await Future.any<void>([
      completer.future,
      Future<void>.delayed(const Duration(seconds: 12)),
    ]);
    if (identical(_voCompleter, completer)) {
      _voCompleter = null;
    }
  }

  Future<void> playFile(String filePath, double volume) async {
    // Web has no local filesystem voice-pack directory; no-op.
  }

  Future<void> stop() async {
    final prev = _voCompleter;
    _voCompleter = null;
    if (prev != null && !prev.isCompleted) prev.complete();
    _el?.pause();
  }
}
