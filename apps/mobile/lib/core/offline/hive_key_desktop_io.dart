import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Desktop/IO fallback when the mobile hardware keystore channel is unavailable
/// (Windows, macOS, Linux shells). Persists a 32-byte random AES-256 key inside
/// the OS application-support directory with owner-only (`0600`) permissions on
/// POSIX platforms.
Future<Uint8List?> loadOrCreateFallbackHiveKey() async {
  try {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final keyFile = File('${dir.path}${Platform.pathSeparator}.watoto_hive.key');
    if (await keyFile.exists()) {
      final bytes = await keyFile.readAsBytes();
      if (bytes.length == 32) return bytes;
    }
    final rng = Random.secure();
    final fresh = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    await keyFile.writeAsBytes(fresh, flush: true);
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', ['600', keyFile.path]);
      } on Object {
        // Ignore if chmod is restricted in a sandboxed desktop environment.
      }
    }
    return fresh;
  } on Object {
    return null;
  }
}
