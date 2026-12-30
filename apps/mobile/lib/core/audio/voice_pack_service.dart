/// Downloadable neural voiceover pack manager (Parent Zone only).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../offline/offline_providers.dart';
import '../security/crypto_utils.dart';

/// Set `--dart-define=WATOTO_VOICE_PACKS_ENABLED=false` to hide the Parent Zone
/// voice-pack downloader if the release host is not yet public.
const voicePacksEnabled = bool.fromEnvironment(
  'WATOTO_VOICE_PACKS_ENABLED',
  defaultValue: true,
);

/// Default HTTPS GitHub Release base URL hosting `en.zip`, `sw.zip`, `fr.zip`,
/// and `voice_pack_index.json`.
const defaultVoicePackBaseUrl = String.fromEnvironment(
  'WATOTO_VOICE_PACK_BASE_URL',
  defaultValue:
      'https://github.com/tkkonline99/Watoto/releases/download/voice-pack-v1',
);

/// Metadata describing one language's neural voiceover pack.
class VoicePackCatalogEntry {
  const VoicePackCatalogEntry({
    required this.langCode,
    required this.voiceName,
    required this.approxSizeMb,
  });

  final String langCode;
  final String voiceName;
  final int approxSizeMb;
}

const voicePackCatalog = <VoicePackCatalogEntry>[
  VoicePackCatalogEntry(
    langCode: 'en',
    voiceName: 'Aria Neural (en-US)',
    approxSizeMb: 60,
  ),
  VoicePackCatalogEntry(
    langCode: 'sw',
    voiceName: 'Rehema Neural (sw-TZ)',
    approxSizeMb: 60,
  ),
  VoicePackCatalogEntry(
    langCode: 'fr',
    voiceName: 'Eloise Neural (fr-FR)',
    approxSizeMb: 60,
  ),
];

/// Manages downloading, verifying (fail-closed SHA-256 over HTTPS), atomically
/// extracting, and resolving offline neural voiceover MP3 clips per language.
class VoicePackService {
  VoicePackService({
    required OfflineStore store,
    http.Client? httpClient,
    Future<Directory> Function()? baseDirProvider,
    this.baseUrl = defaultVoicePackBaseUrl,
  }) : _ownsHttpClient = httpClient == null,
       _http = httpClient ?? http.Client(),
       _baseDirProvider = baseDirProvider ?? getApplicationSupportDirectory {
    _store = store;
  }

  static const int maxCompressedArchiveBytes = 120 * 1024 * 1024; // 120 MB
  static final RegExp _sha256HexRe = RegExp(r'^[a-fA-F0-9]{64}$');

  late final OfflineStore _store;
  final bool _ownsHttpClient;
  final http.Client _http;
  final Future<Directory> Function() _baseDirProvider;
  final String baseUrl;

  static final Set<String> _allowedLangs = {
    for (final e in voicePackCatalog) e.langCode,
  };
  static final RegExp _safeAudioKeyRe = RegExp(r'^[A-Za-z0-9._-]+$');

  static bool _isValidLangCode(String langCode) =>
      _allowedLangs.contains(langCode);

  static bool _isSafeAudioKey(String key) =>
      key.isNotEmpty &&
      key.length <= 128 &&
      !key.contains('..') &&
      !key.contains('/') &&
      !key.contains('\\') &&
      _safeAudioKeyRe.hasMatch(key);

  Uri _requireHttpsUri(String pathSuffix) {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.tryParse('$normalizedBase/$pathSuffix');
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw StateError('Voice pack downloads require a valid HTTPS URL.');
    }
    return uri;
  }

  void dispose() {
    if (_ownsHttpClient) {
      _http.close();
    }
  }

  Directory? _cachedRootDir;
  final Map<String, Set<String>> _installedKeys = {};
  final Set<String> _downloading = {};

  bool get isSupported => !kIsWeb && voicePacksEnabled;

  bool isDownloading(String langCode) => _downloading.contains(langCode);

  bool isInstalled(String langCode) => _store.isVoicePackInstalled(langCode);

  int installedClipCount(String langCode) =>
      _store.voicePackClipCount(langCode);

  Future<Directory> _rootDir() async {
    if (_cachedRootDir != null) return _cachedRootDir!;
    final support = await _baseDirProvider();
    final dir = Directory('${support.path}/voice_packs');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    _cachedRootDir = dir;
    return dir;
  }

  void registerInstalledClips(
    String langCode,
    Directory rootDir,
    Iterable<String> audioKeys,
  ) {
    _cachedRootDir = rootDir;
    _installedKeys[langCode] = {
      for (final k in audioKeys) k.replaceFirst(RegExp(r'\.mp3$'), '').trim(),
    };
  }

  String? resolveDownloadedClip(
    String langCode,
    String? audioKey, {
    bool allowEnglishFallback = false,
  }) {
    if (kIsWeb || audioKey == null || audioKey.trim().isEmpty) return null;
    if (!_isValidLangCode(langCode)) return null;
    final root = _cachedRootDir;
    if (root == null) return null;
    final key = audioKey.trim().replaceFirst(RegExp(r'\.mp3$'), '');
    if (!_isSafeAudioKey(key)) return null;

    String? checkLang(String lang) {
      final known = _installedKeys[lang];
      if (known != null && !known.contains(key)) return null;
      final file = File('${root.path}/$lang/$key.mp3');
      if (file.existsSync()) {
        (_installedKeys[lang] ??= {}).add(key);
        return file.path;
      }
      return null;
    }

    final primary = checkLang(langCode);
    if (primary != null) return primary;
    if (allowEnglishFallback && langCode != 'en') {
      return checkLang('en');
    }
    return null;
  }

  Future<void> warmUpIndex() async {
    if (kIsWeb) return;
    try {
      final root = await _rootDir();
      for (final entry in voicePackCatalog) {
        final langDir = Directory('${root.path}/${entry.langCode}');
        if (!langDir.existsSync()) continue;
        final keys = <String>{};
        await for (final entity in langDir.list(followLinks: false)) {
          if (entity is File && entity.path.toLowerCase().endsWith('.mp3')) {
            final name = entity.uri.pathSegments.last;
            final stem = name.substring(0, name.length - 4);
            if (_isSafeAudioKey(stem)) {
              keys.add(stem);
            }
          }
        }
        _installedKeys[entry.langCode] = keys;
        if (keys.isNotEmpty && !_store.isVoicePackInstalled(entry.langCode)) {
          await _store.setVoicePackInstalled(
            entry.langCode,
            installed: true,
            clipCount: keys.length,
          );
        }
      }
    } catch (_) {
      // Ignore filesystem errors in test environments without path_provider.
    }
  }

  Future<Uint8List> _downloadBytesBounded(Uri uri, int maxBytes) async {
    final request = http.Request('GET', uri);
    final streamed = await _http
        .send(request)
        .timeout(const Duration(minutes: 3));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException(
        'Voice pack download failed (${streamed.statusCode})',
        uri: uri,
      );
    }
    final declaredLength = streamed.contentLength;
    if (declaredLength != null && declaredLength > maxBytes) {
      throw const FormatException(
        'Voice pack archive exceeds maximum allowed download size.',
      );
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in streamed.stream.timeout(
      const Duration(seconds: 45),
    )) {
      received += chunk.length;
      if (received > maxBytes) {
        throw const FormatException(
          'Voice pack archive exceeds maximum allowed download size.',
        );
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// Downloads `<baseUrl>/<langCode>.zip` over HTTPS, requires and verifies a
  /// 64-hex SHA-256 checksum (failing closed if missing or mismatched),
  /// extracts `.mp3` clips into an isolated staging folder, and atomically
  /// swaps them into `<appSupport>/voice_packs/<langCode>/`.
  Future<int> downloadAndInstall(
    String langCode, {
    String? expectedSha256,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Offline voice packs are not supported on Web.');
    }
    if (!_isValidLangCode(langCode)) {
      throw ArgumentError.value(langCode, 'langCode', 'Unsupported language');
    }
    if (_downloading.contains(langCode)) {
      return installedClipCount(langCode);
    }
    _downloading.add(langCode);
    try {
      final zipUri = _requireHttpsUri('$langCode.zip');
      var requiredSha = expectedSha256?.trim();
      if (requiredSha == null || requiredSha.isEmpty) {
        requiredSha = await _fetchManifestZipSha256(langCode);
      }
      // Fail-closed: never extract an archive without a verified SHA-256 digest.
      if (requiredSha == null || !_sha256HexRe.hasMatch(requiredSha)) {
        throw const FormatException(
          'Voice pack SHA-256 checksum is missing or malformed.',
        );
      }

      final bytes = await _downloadBytesBounded(
        zipUri,
        maxCompressedArchiveBytes,
      );
      final actualSha = sha256.convert(bytes).toString().toLowerCase();
      if (!constantTimeStringEqual(actualSha, requiredSha.toLowerCase())) {
        throw const FormatException('Voice pack SHA-256 digest mismatch.');
      }

      final root = await _rootDir();
      final langDirPath = '${root.path}/$langCode';
      final stagingDirPath =
          '${root.path}/.staging_${langCode}_${DateTime.now().microsecondsSinceEpoch}';

      final extractedKeys = await Isolate.run<Set<String>>(
        () => _extractMp3ArchiveAtomically(
          bytes,
          stagingDirPath: stagingDirPath,
          targetDirPath: langDirPath,
        ),
      );

      _installedKeys[langCode] = extractedKeys;
      await _store.setVoicePackInstalled(
        langCode,
        installed: extractedKeys.isNotEmpty,
        clipCount: extractedKeys.length,
      );
      return extractedKeys.length;
    } finally {
      _downloading.remove(langCode);
    }
  }

  Future<void> removePack(String langCode) async {
    if (!_isValidLangCode(langCode)) return;
    _installedKeys.remove(langCode);
    await _store.setVoicePackInstalled(langCode, installed: false);
    if (kIsWeb) return;
    try {
      final root = await _rootDir();
      final langDir = Directory('${root.path}/$langCode');
      if (langDir.existsSync()) {
        await langDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<String?> _fetchManifestZipSha256(String langCode) async {
    try {
      final uri = _requireHttpsUri('voice_pack_index.json');
      final rawBytes = await _downloadBytesBounded(uri, 2 * 1024 * 1024);
      final decoded = jsonDecode(utf8.decode(rawBytes));
      if (decoded is! Map) return null;
      final zips = decoded['zips'];
      if (zips is Map) {
        final entry = zips[langCode];
        if (entry is Map && entry['sha256'] is String) {
          return (entry['sha256'] as String).trim();
        }
        if (entry is String) return entry.trim();
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

bool _looksLikeMp3Header(List<int> bytes) {
  if (bytes.length < 4) return false;
  // 'ID3' tag header
  if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) return true;
  // Raw MPEG frame sync (11 set bits: 0xFF followed by 0xE0..0xFF)
  if (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) return true;
  return false;
}

Set<String> _extractMp3ArchiveAtomically(
  Uint8List bytes, {
  required String stagingDirPath,
  required String targetDirPath,
}) {
  const maxExtractedFiles = 15000;
  const maxSingleFileBytes = 25 * 1024 * 1024; // 25 MB
  const maxTotalExtractedBytes = 350 * 1024 * 1024; // 350 MB

  final stagingDir = Directory(stagingDirPath);
  if (stagingDir.existsSync()) {
    stagingDir.deleteSync(recursive: true);
  }
  stagingDir.createSync(recursive: true);

  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    final extractedKeys = <String>{};
    var declaredTotalBytes = 0;
    var actualTotalBytes = 0;

    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (extractedKeys.length >= maxExtractedFiles) {
        throw const FormatException(
          'Voice pack archive exceeds maximum clip count.',
        );
      }
      final normalized = file.name.replaceAll('\\', '/');
      if (normalized.contains('..') || normalized.startsWith('/')) {
        continue; // Guard against ZipSlip path traversal.
      }
      final baseName = normalized.split('/').last;
      if (!baseName.toLowerCase().endsWith('.mp3')) continue;
      final stem = baseName.substring(0, baseName.length - 4);
      if (!VoicePackService._isSafeAudioKey(stem)) continue;

      // Zip-bomb pre-decompression guard: check central-directory uncompressed
      // size header BEFORE invoking `file.content` zlib inflation.
      if (file.size < 0 || file.size > maxSingleFileBytes) {
        throw const FormatException(
          'Voice pack clip exceeds maximum allowed size.',
        );
      }
      declaredTotalBytes += file.size;
      if (declaredTotalBytes > maxTotalExtractedBytes) {
        throw const FormatException(
          'Voice pack archive exceeds maximum extracted size.',
        );
      }

      final content = file.content as List<int>;
      if (content.length > maxSingleFileBytes) {
        throw const FormatException(
          'Voice pack clip exceeds maximum allowed size.',
        );
      }
      actualTotalBytes += content.length;
      if (actualTotalBytes > maxTotalExtractedBytes) {
        throw const FormatException(
          'Voice pack archive exceeds maximum extracted size.',
        );
      }
      if (!_looksLikeMp3Header(content)) {
        throw const FormatException(
          'Voice pack entry failed MP3 header validation.',
        );
      }

      final outFile = File('${stagingDir.path}/$baseName');
      outFile.writeAsBytesSync(content, flush: true);
      extractedKeys.add(stem);
    }

    // Atomic directory swap so a partial failure never leaves a half-extracted pack.
    final targetDir = Directory(targetDirPath);
    final backupDir = Directory('${targetDirPath}_old');
    if (backupDir.existsSync()) {
      backupDir.deleteSync(recursive: true);
    }
    if (targetDir.existsSync()) {
      targetDir.renameSync(backupDir.path);
    }
    stagingDir.renameSync(targetDir.path);
    if (backupDir.existsSync()) {
      backupDir.deleteSync(recursive: true);
    }
    return extractedKeys;
  } catch (_) {
    if (stagingDir.existsSync()) {
      try {
        stagingDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    rethrow;
  }
}

final voicePackTickProvider = StateProvider<int>((_) => 0);

final voicePackServiceProvider = Provider<VoicePackService>((ref) {
  final store = ref.watch(offlineStoreProvider);
  final svc = VoicePackService(store: store);
  ref.onDispose(svc.dispose);
  return svc;
});
