import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const _kWebStorageKey = 'watoto.hive_aes_256.v1';

/// Browser fallback for [loadOrCreatePlatformFallbackKey]: persists a 32-byte
/// random AES-256 key in origin-scoped `localStorage` so IndexedDB frames stay
/// encrypted with a stable per-browser key.
Future<Uint8List?> loadOrCreateFallbackHiveKey() async {
  try {
    final existing = web.window.localStorage.getItem(_kWebStorageKey);
    if (existing != null && existing.isNotEmpty) {
      final decoded = base64Decode(existing);
      if (decoded.length == 32) return decoded;
    }
    final rng = Random.secure();
    final fresh = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    web.window.localStorage.setItem(_kWebStorageKey, base64Encode(fresh));
    return fresh;
  } on Object {
    return null;
  }
}
