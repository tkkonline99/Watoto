import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// 6-byte header (`WDPAPI`) marking a Windows DPAPI-encrypted Hive key blob.
const List<int> _kDpapiMagic = <int>[0x57, 0x44, 0x50, 0x41, 0x50, 0x49];

/// Desktop/IO Hive key manager:
/// - **Windows**: Protects the 32-byte AES-256 key at rest using Windows DPAPI
///   (`CryptProtectData` / `CryptUnprotectData` with `CRYPTPROTECT_UI_FORBIDDEN`),
///   transparently upgrading any legacy raw 32-byte `.watoto_hive.key` file.
/// - **POSIX (macOS / Linux)**: Enforces owner-only `0600` file permissions.
Future<Uint8List?> loadOrCreateFallbackHiveKey({Directory? overrideDir}) async {
  try {
    final dir = overrideDir ?? await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final keyFile = File('${dir.path}${Platform.pathSeparator}.watoto_hive.key');

    if (await keyFile.exists()) {
      final bytes = await keyFile.readAsBytes();
      if (Platform.isWindows && _hasDpapiMagic(bytes)) {
        final payload = Uint8List.sublistView(bytes, _kDpapiMagic.length);
        final unwrapped = dpapiUnprotectBytes(payload);
        if (unwrapped != null && unwrapped.length == 32) {
          return unwrapped;
        }
        // Refuse to overwrite an existing DPAPI key file if decryption failed!
        return null;
      }
      if (bytes.length == 32) {
        // Legacy raw 32-byte key: upgrade in place to DPAPI on Windows.
        if (Platform.isWindows) {
          final wrapped = dpapiProtectBytes(bytes);
          if (wrapped != null) {
            final framed = Uint8List(_kDpapiMagic.length + wrapped.length)
              ..setRange(0, _kDpapiMagic.length, _kDpapiMagic)
              ..setRange(_kDpapiMagic.length, _kDpapiMagic.length + wrapped.length, wrapped);
            await keyFile.writeAsBytes(framed, flush: true);
          }
        }
        return bytes;
      }
    }

    final rng = Random.secure();
    final fresh = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );

    if (Platform.isWindows) {
      final wrapped = dpapiProtectBytes(fresh);
      if (wrapped != null) {
        final framed = Uint8List(_kDpapiMagic.length + wrapped.length)
          ..setRange(0, _kDpapiMagic.length, _kDpapiMagic)
          ..setRange(_kDpapiMagic.length, _kDpapiMagic.length + wrapped.length, wrapped);
        await keyFile.writeAsBytes(framed, flush: true);
        return fresh;
      }
    }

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

bool _hasDpapiMagic(Uint8List bytes) {
  if (bytes.length <= _kDpapiMagic.length) return false;
  for (var i = 0; i < _kDpapiMagic.length; i++) {
    if (bytes[i] != _kDpapiMagic[i]) return false;
  }
  return true;
}

// ------------------------- Windows DPAPI FFI -------------------------

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _LocalAllocNative = Pointer<Void> Function(Uint32 uFlags, IntPtr uBytes);
typedef _LocalAllocDart = Pointer<Void> Function(int uFlags, int uBytes);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

typedef _CryptProtectNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptProtectDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptUnprotectNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Void>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptUnprotectDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Void>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

const int _lmemZeroInit = 0x0040;
const int _cryptProtectUiForbidden = 0x01;

/// Encrypts [plain] under the current Windows user's DPAPI master key.
Uint8List? dpapiProtectBytes(Uint8List plain) {
  if (!Platform.isWindows || plain.isEmpty) return null;
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final crypt32 = DynamicLibrary.open('crypt32.dll');
  final localAlloc =
      kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
  final localFree =
      kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  final cryptProtect =
      crypt32.lookupFunction<_CryptProtectNative, _CryptProtectDart>('CryptProtectData');

  final inBuf = localAlloc(_lmemZeroInit, plain.length).cast<Uint8>();
  final blobsMem = localAlloc(_lmemZeroInit, sizeOf<_DataBlob>() * 2);
  if (inBuf == nullptr || blobsMem == nullptr) {
    if (inBuf != nullptr) localFree(inBuf.cast());
    if (blobsMem != nullptr) localFree(blobsMem);
    return null;
  }

  final inBlob = blobsMem.cast<_DataBlob>();
  final outBlob = Pointer<_DataBlob>.fromAddress(
    blobsMem.address + sizeOf<_DataBlob>(),
  );

  try {
    inBuf.asTypedList(plain.length).setAll(0, plain);
    inBlob.ref.cbData = plain.length;
    inBlob.ref.pbData = inBuf;

    final ok = cryptProtect(
      inBlob,
      nullptr,
      nullptr,
      nullptr,
      nullptr,
      _cryptProtectUiForbidden,
      outBlob,
    );
    if (ok == 0 || outBlob.ref.pbData == nullptr || outBlob.ref.cbData <= 0) {
      return null;
    }
    try {
      return Uint8List.fromList(
        outBlob.ref.pbData.asTypedList(outBlob.ref.cbData),
      );
    } finally {
      localFree(outBlob.ref.pbData.cast());
    }
  } finally {
    // Zero plaintext native buffer before freeing.
    inBuf.asTypedList(plain.length).fillRange(0, plain.length, 0);
    localFree(inBuf.cast());
    localFree(blobsMem);
  }
}

/// Decrypts a Windows DPAPI blob produced by [dpapiProtectBytes].
Uint8List? dpapiUnprotectBytes(Uint8List cipherBytes) {
  if (!Platform.isWindows || cipherBytes.isEmpty) return null;
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final crypt32 = DynamicLibrary.open('crypt32.dll');
  final localAlloc =
      kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
  final localFree =
      kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  final cryptUnprotect =
      crypt32.lookupFunction<_CryptUnprotectNative, _CryptUnprotectDart>(
    'CryptUnprotectData',
  );

  final inBuf = localAlloc(_lmemZeroInit, cipherBytes.length).cast<Uint8>();
  final blobsMem = localAlloc(_lmemZeroInit, sizeOf<_DataBlob>() * 2);
  if (inBuf == nullptr || blobsMem == nullptr) {
    if (inBuf != nullptr) localFree(inBuf.cast());
    if (blobsMem != nullptr) localFree(blobsMem);
    return null;
  }

  final inBlob = blobsMem.cast<_DataBlob>();
  final outBlob = Pointer<_DataBlob>.fromAddress(
    blobsMem.address + sizeOf<_DataBlob>(),
  );

  try {
    inBuf.asTypedList(cipherBytes.length).setAll(0, cipherBytes);
    inBlob.ref.cbData = cipherBytes.length;
    inBlob.ref.pbData = inBuf;

    final ok = cryptUnprotect(
      inBlob,
      nullptr,
      nullptr,
      nullptr,
      nullptr,
      _cryptProtectUiForbidden,
      outBlob,
    );
    if (ok == 0 || outBlob.ref.pbData == nullptr || outBlob.ref.cbData <= 0) {
      return null;
    }
    try {
      final len = outBlob.ref.cbData;
      final outSlice = outBlob.ref.pbData.asTypedList(len);
      final copy = Uint8List.fromList(outSlice);
      outSlice.fillRange(0, len, 0);
      return copy;
    } finally {
      localFree(outBlob.ref.pbData.cast());
    }
  } finally {
    localFree(inBuf.cast());
    localFree(blobsMem);
  }
}
