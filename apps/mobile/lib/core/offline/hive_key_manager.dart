import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'hive_key_desktop_stub.dart'
    if (dart.library.io) 'hive_key_desktop_io.dart';

/// Manages the 256-bit (32-byte) AES encryption key for local Hive storage:
/// - **iOS / macOS**: Stored in Apple Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`)
///   via the `app.watoto.keystore` MethodChannel in `AppDelegate.swift`.
/// - **Android**: Wrapped with a hardware-backed `AndroidKeyStore` AES-256-GCM
///   master key via `app.watoto.keystore` in `MainActivity.kt`.
/// - **Windows**: Wrapped with OS-level Windows DPAPI (`CryptProtectData` bound
///   to current user logon credentials) in the application-support directory.
/// - **Linux**: Stored with strict owner-only (`0600`) permissions in app support.
/// - **Web**: Wrapped with a non-extractable WebCrypto `AES-GCM` `CryptoKey`
///   persisted in IndexedDB (never raw key material in `localStorage`).
class HiveKeyManager {
  const HiveKeyManager._();

  static const MethodChannel _channel = MethodChannel('app.watoto.keystore');

  /// Loads the existing 32-byte Hive AES-256 key or creates and persists a new
  /// cryptographically random one.
  ///
  /// On Android and iOS, refuses to silently fall back to an unencrypted disk
  /// key file if the native hardware keystore returns an error or null (preventing
  /// silent key downgrade on mobile devices; only falls through on
  /// [MissingPluginException] in host-side widget/integration test runners).
  static Future<Uint8List?> loadOrCreateKey() async {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
    final isMacOs = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

    if (isMobile || isMacOs) {
      try {
        final raw = await _channel.invokeMethod<Uint8List>(
          'getOrCreateHiveKey',
        );
        if (raw != null && raw.length == 32) {
          return raw;
        }
        if (isMobile) {
          throw StateError(
            'Mobile hardware keystore returned an invalid Hive key.',
          );
        }
      } on MissingPluginException {
        // Host-side Flutter test runner or macOS desktop build without channel:
        // fall through to OS desktop key storage.
      } on PlatformException catch (e) {
        if (isMobile) {
          throw StateError(
            'Mobile hardware keystore unavailable (${e.code}); refusing plaintext key fallback.',
          );
        }
      }
    }
    return loadOrCreateFallbackHiveKey();
  }

  /// Toggles OS screen-capture / app-switcher thumbnail protection (`FLAG_SECURE`
  /// on Android, privacy blur curtain on iOS) while adult credential or recovery
  /// screens are visible. Best-effort no-op on platforms without a native handler.
  static Future<void> setSecureScreen(bool enabled) async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('setSecureScreen', {'secure': enabled});
    } on Object {
      // Ignore in widget tests or platforms without the MethodChannel.
    }
  }
}
