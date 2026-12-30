import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const _kLegacyPlainStorageKey = 'watoto.hive_aes_256.v1';
const _kWrappedStorageKey = 'watoto.hive_aes_256.wrapped_v2';
const _kIdbName = 'watoto_keystore_v2';
const _kIdbStore = 'keys';
const _kMasterKeyId = 'master_aes_gcm_v2';

Uint8List? _sessionCachedKey;

/// Browser Hive key manager:
/// Wraps the 32-byte Hive AES-256 key using WebCrypto (`crypto.subtle`) under a
/// **non-extractable (`extractable: false`) 256-bit AES-GCM `CryptoKey`** stored
/// in IndexedDB. Legacy raw Base64 keys in `localStorage` are migrated once and
/// immediately scrubbed from `localStorage`.
Future<Uint8List?> loadOrCreateFallbackHiveKey() async {
  if (_sessionCachedKey != null) return _sessionCachedKey;
  try {
    final masterKey = await _getOrCreateNonExtractableMasterKey();
    final wrappedRaw = web.window.localStorage.getItem(_kWrappedStorageKey);
    if (masterKey != null && wrappedRaw != null && wrappedRaw.isNotEmpty) {
      final parsed = jsonDecode(wrappedRaw) as Map<String, dynamic>;
      final iv = base64Decode(parsed['iv'] as String);
      final ct = base64Decode(parsed['ct'] as String);
      final unwrapped = await _aesGcmDecrypt(masterKey, iv, ct);
      if (unwrapped != null && unwrapped.length == 32) {
        _sessionCachedKey = unwrapped;
        return unwrapped;
      }
      // Do not overwrite an existing wrapped key if decryption fails.
      return null;
    }

    // Check for legacy plaintext localStorage key to migrate & scrub.
    Uint8List? candidate;
    final legacy = web.window.localStorage.getItem(_kLegacyPlainStorageKey);
    if (legacy != null && legacy.isNotEmpty) {
      final decoded = base64Decode(legacy);
      if (decoded.length == 32) {
        candidate = decoded;
      }
    }
    candidate ??= Uint8List.fromList(
      List<int>.generate(32, (_) => Random.secure().nextInt(256)),
    );

    if (masterKey != null) {
      final iv = Uint8List.fromList(
        List<int>.generate(12, (_) => Random.secure().nextInt(256)),
      );
      final ct = await _aesGcmEncrypt(masterKey, iv, candidate);
      if (ct != null) {
        web.window.localStorage.setItem(
          _kWrappedStorageKey,
          jsonEncode({'iv': base64Encode(iv), 'ct': base64Encode(ct)}),
        );
        web.window.localStorage.removeItem(_kLegacyPlainStorageKey);
      }
    }
    _sessionCachedKey = candidate;
    return candidate;
  } on Object {
    return null;
  }
}

Future<JSObject?> _getOrCreateNonExtractableMasterKey() async {
  try {
    final cryptoObj = globalContext.getProperty('crypto'.toJS) as JSObject?;
    final subtle = cryptoObj?.getProperty('subtle'.toJS) as JSObject?;
    final idb = globalContext.getProperty('indexedDB'.toJS) as JSObject?;
    if (subtle == null || idb == null) return null;

    final db = await _openKeystoreIdb(idb);
    if (db == null) return null;

    final existing = await _idbGet(db, _kMasterKeyId);
    if (existing != null) return existing;

    final alg = JSObject()
      ..setProperty('name'.toJS, 'AES-GCM'.toJS)
      ..setProperty('length'.toJS, 256.toJS);
    final usages = <JSString>['encrypt'.toJS, 'decrypt'.toJS].toJS;
    final genPromise = subtle.callMethod<JSPromise<JSObject>>(
      'generateKey'.toJS,
      alg,
      false.toJS, // extractable: false
      usages,
    );
    final generated = await genPromise.toDart;
    await _idbPut(db, _kMasterKeyId, generated);
    return generated;
  } on Object {
    return null;
  }
}

Future<Uint8List?> _aesGcmEncrypt(
  JSObject key,
  Uint8List iv,
  Uint8List plain,
) async {
  try {
    final subtle = (globalContext.getProperty('crypto'.toJS) as JSObject)
        .getProperty('subtle'.toJS) as JSObject;
    final alg = JSObject()
      ..setProperty('name'.toJS, 'AES-GCM'.toJS)
      ..setProperty('iv'.toJS, iv.toJS);
    final promise = subtle.callMethod<JSPromise<JSArrayBuffer>>(
      'encrypt'.toJS,
      alg,
      key,
      plain.toJS,
    );
    final buf = await promise.toDart;
    return buf.toDart.asUint8List();
  } on Object {
    return null;
  }
}

Future<Uint8List?> _aesGcmDecrypt(
  JSObject key,
  Uint8List iv,
  Uint8List ct,
) async {
  try {
    final subtle = (globalContext.getProperty('crypto'.toJS) as JSObject)
        .getProperty('subtle'.toJS) as JSObject;
    final alg = JSObject()
      ..setProperty('name'.toJS, 'AES-GCM'.toJS)
      ..setProperty('iv'.toJS, iv.toJS);
    final promise = subtle.callMethod<JSPromise<JSArrayBuffer>>(
      'decrypt'.toJS,
      alg,
      key,
      ct.toJS,
    );
    final buf = await promise.toDart;
    return buf.toDart.asUint8List();
  } on Object {
    return null;
  }
}

Future<JSObject?> _openKeystoreIdb(JSObject idb) async {
  final completer = Completer<JSObject?>();
  final req = idb.callMethod<JSObject>('open'.toJS, _kIdbName.toJS, 1.toJS);
  req.setProperty(
    'onupgradeneeded'.toJS,
    ((JSAny? _) {
      final db = req.getProperty('result'.toJS) as JSObject;
      db.callMethod<JSObject>('createObjectStore'.toJS, _kIdbStore.toJS);
    }).toJS,
  );
  req.setProperty(
    'onsuccess'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.complete(req.getProperty('result'.toJS) as JSObject?);
      }
    }).toJS,
  );
  req.setProperty(
    'onerror'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS,
  );
  return completer.future;
}

Future<JSObject?> _idbGet(JSObject db, String key) async {
  final completer = Completer<JSObject?>();
  final tx = db.callMethod<JSObject>(
    'transaction'.toJS,
    _kIdbStore.toJS,
    'readonly'.toJS,
  );
  final store = tx.callMethod<JSObject>('objectStore'.toJS, _kIdbStore.toJS);
  final req = store.callMethod<JSObject>('get'.toJS, key.toJS);
  req.setProperty(
    'onsuccess'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) {
        final res = req.getProperty('result'.toJS);
        completer.complete(res.isUndefinedOrNull ? null : res as JSObject);
      }
    }).toJS,
  );
  req.setProperty(
    'onerror'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS,
  );
  return completer.future;
}

Future<void> _idbPut(JSObject db, String key, JSObject value) async {
  final completer = Completer<void>();
  final tx = db.callMethod<JSObject>(
    'transaction'.toJS,
    _kIdbStore.toJS,
    'readwrite'.toJS,
  );
  final store = tx.callMethod<JSObject>('objectStore'.toJS, _kIdbStore.toJS);
  final req = store.callMethod<JSObject>('put'.toJS, value, key.toJS);
  req.setProperty(
    'onsuccess'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS,
  );
  req.setProperty(
    'onerror'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS,
  );
  return completer.future;
}
