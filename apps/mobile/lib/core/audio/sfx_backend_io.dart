import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Mobile/desktop SFX & voice-pack backend: audioplayers.
/// Uses a small round-robin pool for overlapping UI SFX so button taps never
/// cut off celebration/reward sounds, and awaits completion on voice-pack
/// narration files so Kibo lip-sync and step auto-advance stay synchronized.
class SfxBackend {
  static const int _poolSize = 3;
  final List<AudioPlayer> _sfxPool = [];
  int _nextSfx = 0;
  AudioPlayer? _voPlayer;
  Completer<void>? _voCompleter;

  AudioPlayer _acquireSfxPlayer() {
    if (_sfxPool.length < _poolSize) {
      final p = AudioPlayer();
      _sfxPool.add(p);
      return p;
    }
    final p = _sfxPool[_nextSfx % _poolSize];
    _nextSfx = (_nextSfx + 1) % _poolSize;
    return p;
  }

  Future<void> play(String asset, double volume) async {
    final player = _acquireSfxPlayer();
    await player.stop();
    await player.play(AssetSource(asset), volume: volume);
  }

  Future<void> playVoAsset(String asset, double volume) =>
      _playVoSource(AssetSource(asset), volume);

  Future<void> playFile(String filePath, double volume) =>
      _playVoSource(DeviceFileSource(filePath), volume);

  Future<void> _playVoSource(Source source, double volume) async {
    final prev = _voCompleter;
    if (prev != null && !prev.isCompleted) {
      prev.complete();
    }
    final completer = Completer<void>();
    _voCompleter = completer;
    final player = _voPlayer ??= AudioPlayer();
    await player.stop();
    final sub = player.onPlayerComplete.listen((_) {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await player.play(source, volume: volume);
      await Future.any<void>([
        completer.future,
        Future<void>.delayed(const Duration(seconds: 12)),
      ]);
    } finally {
      await sub.cancel();
      if (identical(_voCompleter, completer)) {
        _voCompleter = null;
      }
    }
  }

  Future<void> stop() async {
    final active = _voCompleter;
    _voCompleter = null;
    if (active != null && !active.isCompleted) {
      active.complete();
    }
    await _voPlayer?.stop();
    for (final p in _sfxPool) {
      await p.stop();
    }
  }
}
