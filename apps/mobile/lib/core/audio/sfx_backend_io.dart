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

  Future<void> playFile(String filePath, double volume) async {
    final player = _voPlayer ??= AudioPlayer();
    await player.stop();
    final done = player.onPlayerComplete.first;
    await player.play(DeviceFileSource(filePath), volume: volume);
    await Future.any<void>([
      done,
      Future<void>.delayed(const Duration(seconds: 12)),
    ]);
  }

  Future<void> stop() async {
    await _voPlayer?.stop();
    for (final p in _sfxPool) {
      await p.stop();
    }
  }
}
