import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'hive_key_desktop_stub.dart'
    if (dart.library.io) 'hive_key_desktop_io.dart';

/// Manages the 256-bit (32-byte) AES encryption key for local Hive storage:
/// - **iOS**: Stored in Apple Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`)
///   via the `app.watoto.keystore` MethodChannel in `AppDelegate.swift`.
/// - **Android**: Wrapped with a hardware-backed `AndroidKeyStore` AES-256-GCM
///   master key via `app.watoto.keystore` in `MainActivity.kt`.
/// - **Desktop / Web**: Falls back to an owner-only (`0600`) key file in the
///   OS application-support directory (or origin-scoped storage on Web).
class HiveKeyManager {
  const HiveKeyManager._();

  static const MethodChannel _channel = MethodChannel('app.watoto.keystore');

  /// Loads the existing 32-byte Hive AES-256 key or creates and persists a new
  /// cryptographically random one.
  static Future<Uint8List?> loadOrCreateKey() async {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
    if (isMobile) {
      try {
        final raw = await _channel.invokeMethod<Uint8List>(
          'getOrCreateHiveKey',
        );
        if (raw != null && raw.length == 32) {
          return raw;
        }
      } on MissingPluginException {
        // Fall through to local fallback (e.g. host-side integration harness).
      } on PlatformException {
        // Fall through to local fallback if hardware keystore is unavailable.
      }
    }
    return loadOrCreateFallbackHiveKey();
  }
}
