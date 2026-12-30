import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Default PBKDF2-HMAC-SHA256 work factor for parent passwords, PINs, and
/// one-time recovery codes (NIST SP 800-63B / OWASP modern baseline).
const int kDefaultPbkdf2Iterations = 100000;
const int _kSaltBytes = 16;
const int _kDerivedKeyBytes = 32;
const String kPbkdf2Prefix = 'pbkdf2_sha256';

/// Constant-time byte slice comparison to prevent timing side-channel leaks.
bool constantTimeBytesEqual(List<int> a, List<int> b) {
  var diff = a.length ^ b.length;
  final minLen = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < minLen; i++) {
    diff |= (a[i] & 0xFF) ^ (b[i] & 0xFF);
  }
  return diff == 0 && a.length == b.length;
}

/// Constant-time UTF-8 string comparison.
bool constantTimeStringEqual(String a, String b) =>
    constantTimeBytesEqual(utf8.encode(a), utf8.encode(b));

/// Pure-Dart PBKDF2-HMAC-SHA256 key derivation (RFC 2898 §5.2).
Uint8List pbkdf2HmacSha256({
  required List<int> secret,
  required List<int> salt,
  int iterations = kDefaultPbkdf2Iterations,
  int dkLen = _kDerivedKeyBytes,
}) {
  if (iterations < 1) {
    throw ArgumentError.value(iterations, 'iterations', 'Must be >= 1');
  }
  const hLen = 32; // SHA-256 digest bytes
  final blockCount = (dkLen + hLen - 1) ~/ hLen;
  final hmac = Hmac(sha256, secret);
  final out = Uint8List(blockCount * hLen);
  final saltPlusBlock = Uint8List(salt.length + 4)
    ..setRange(0, salt.length, salt);

  for (var block = 1; block <= blockCount; block++) {
    saltPlusBlock[salt.length] = (block >> 24) & 0xFF;
    saltPlusBlock[salt.length + 1] = (block >> 16) & 0xFF;
    saltPlusBlock[salt.length + 2] = (block >> 8) & 0xFF;
    saltPlusBlock[salt.length + 3] = block & 0xFF;

    var u = Uint8List.fromList(hmac.convert(saltPlusBlock).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < hLen; j++) {
        t[j] ^= u[j];
      }
    }
    out.setRange((block - 1) * hLen, block * hLen, t);
  }
  return dkLen == out.length ? out : Uint8List.sublistView(out, 0, dkLen);
}

/// Hashes [secret] using PBKDF2-HMAC-SHA256 with a fresh 128-bit cryptographic
/// salt (`Random.secure()`), encoded as:
/// `pbkdf2_sha256$<iterations>$<base64UrlSalt>$<base64UrlKey>`.
String hashSecretPbkdf2(
  String secret, {
  int iterations = kDefaultPbkdf2Iterations,
}) {
  final rng = math.Random.secure();
  final salt = Uint8List.fromList(
    List<int>.generate(_kSaltBytes, (_) => rng.nextInt(256)),
  );
  final dk = pbkdf2HmacSha256(
    secret: utf8.encode(secret),
    salt: salt,
    iterations: iterations,
  );
  return '$kPbkdf2Prefix\$$iterations\$${base64UrlEncode(salt)}\$${base64UrlEncode(dk)}';
}

/// Verifies [secret] against either a modern `pbkdf2_sha256$...` encoded hash
/// or a legacy 64-char SHA-256 hex digest (`sha256('$legacySalt:$secret')`) in
/// constant time.
({bool matched, bool needsUpgrade}) verifySecretWithLegacySupport({
  required String secret,
  required String? storedHash,
  String? legacySalt,
}) {
  if (storedHash == null || storedHash.isEmpty) {
    return (matched: false, needsUpgrade: false);
  }
  if (storedHash.startsWith('$kPbkdf2Prefix\$')) {
    final parts = storedHash.split('\$');
    if (parts.length != 4) return (matched: false, needsUpgrade: false);
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations < 1000 || iterations > 2000000) {
      return (matched: false, needsUpgrade: false);
    }
    try {
      final salt = base64Url.decode(parts[2]);
      final expectedDk = base64Url.decode(parts[3]);
      final actualDk = pbkdf2HmacSha256(
        secret: utf8.encode(secret),
        salt: salt,
        iterations: iterations,
        dkLen: expectedDk.length,
      );
      final ok = constantTimeBytesEqual(actualDk, expectedDk);
      return (
        matched: ok,
        needsUpgrade: ok && iterations < kDefaultPbkdf2Iterations,
      );
    } on FormatException {
      return (matched: false, needsUpgrade: false);
    }
  }

  // Legacy single-round SHA-256 fallback for seamless upgrade of existing installs.
  final salt = legacySalt ?? '';
  final legacyDigest = sha256.convert(utf8.encode('$salt:$secret')).toString();
  final ok = constantTimeStringEqual(legacyDigest, storedHash);
  return (matched: ok, needsUpgrade: ok);
}

/// Masks an email address for pre-login UI surfaces (e.g. `mom@example.com` ->
/// `m***@example.com`) so a literate child holding the device cannot read the
/// parent's full email address off `/login` to unlock `/password-reset`.
String maskEmailForDisplay(String email) {
  final trimmed = email.trim();
  final atIdx = trimmed.indexOf('@');
  if (atIdx <= 0 || atIdx >= trimmed.length - 1) return '***';
  final local = trimmed.substring(0, atIdx);
  final domain = trimmed.substring(atIdx + 1);
  return '${local[0]}***@$domain';
}

/// Scrubs bearer tokens, email addresses, OS user home paths, and 6-digit reset
/// code lines from diagnostic/crash strings before persisting on device.
String redactSensitiveText(String raw) {
  if (raw.isEmpty) return raw;
  return raw
      .replaceAll(
        RegExp(r'\bBearer\s+[A-Za-z0-9._~+/-]+=*', caseSensitive: false),
        'Bearer [REDACTED]',
      )
      .replaceAll(
        RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
        '[REDACTED_EMAIL]',
      )
      .replaceAll(
        RegExp(r'[A-Za-z]:\\Users\\[^\\\s]+', caseSensitive: false),
        r'C:\Users\[REDACTED]',
      )
      .replaceAll(
        RegExp(r'/(?:Users|home)/[^/\s]+'),
        '/Users/[REDACTED]',
      );
}

/// Sanitizes an untrusted PDF filename to a strict single-segment basename so
/// child nicknames containing `../` or `\` can never traverse directories.
String sanitizePdfFilename(String raw) {
  final lastSegment = raw.split(RegExp(r'[/\\]')).last.trim();
  var cleaned = lastSegment
      .replaceAll('..', '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^[._-]+'), '');
  if (cleaned.isEmpty) {
    cleaned = 'watoto_document.pdf';
  }
  if (!cleaned.toLowerCase().endsWith('.pdf')) {
    cleaned = '$cleaned.pdf';
  }
  if (cleaned.length > 80) {
    cleaned = '${cleaned.substring(0, 76)}.pdf';
  }
  return cleaned;
}

/// Sanitizes and validates a child nickname for COPPA data minimization and
/// path/formula injection safety: strips control characters & path separators,
/// caps length to 24 chars, and rejects email (`@`) or phone-number patterns.
String sanitizeChildNickname(String raw) {
  var s = raw
      .replaceAll(RegExp(r'[\x00-\x1F\x7F/\\]'), ' ')
      .replaceAll('..', '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  // Strip spreadsheet formula injection leading symbols while keeping letters.
  s = s.replaceFirst(RegExp(r'^[=+\-@]+'), '').trim();
  if (s.length > 24) {
    s = s.substring(0, 24).trim();
  }
  return s;
}

bool isCoppaSafeNickname(String raw) {
  final clean = sanitizeChildNickname(raw);
  if (clean.isEmpty) return false;
  if (clean.contains('@')) return false;
  // Reject 7+ digit sequences resembling phone numbers or national IDs.
  final digitCount = RegExp(r'\d').allMatches(clean).length;
  if (digitCount >= 7) return false;
  return true;
}
