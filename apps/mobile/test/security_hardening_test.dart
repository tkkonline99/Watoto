import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watoto_mobile/core/ai/watoto_ai_engine.dart';
import 'package:watoto_mobile/core/audio/voice_pack_service.dart';
import 'package:watoto_mobile/core/offline/hive_key_desktop_io.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/core/offline/store_error.dart';
import 'package:watoto_mobile/core/security/crypto_utils.dart';
import 'package:watoto_mobile/domain/models/consent.dart';
import 'package:watoto_mobile/features/parent/pdf_download_io.dart';
import 'package:watoto_mobile/router/return_to.dart';

Uint8List _zipOf(Map<String, List<int>> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('watoto_sec_hardening_');
    Hive.init(tempDir.path);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('1. Modern Cryptography, Key Wrapping & Encrypted Hive Fail-Closed', () {
    test('PBKDF2-HMAC-SHA256 hashes uniquely, verifies in constant time, and upgrades legacy SHA-256', () {
      final h1 = hashSecretPbkdf2('MyStrongPass99!', iterations: 10000);
      final h2 = hashSecretPbkdf2('MyStrongPass99!', iterations: 10000);
      expect(h1, startsWith('pbkdf2_sha256\$10000\$'));
      expect(h1, isNot(equals(h2)), reason: 'random per-hash CSPRNG salt');

      final ok = verifySecretWithLegacySupport(
        secret: 'MyStrongPass99!',
        storedHash: h1,
      );
      expect(ok.matched, isTrue);
      expect(ok.needsUpgrade, isTrue, reason: '10k < 100k default upgrades');

      final bad = verifySecretWithLegacySupport(
        secret: 'WrongPass99!',
        storedHash: h1,
      );
      expect(bad.matched, isFalse);

      // Legacy single-round SHA-256 compatibility + upgrade flag
      const legacySalt = 'salt-uuid-1';
      final legacyHash = sha256.convert(utf8.encode('$legacySalt:1234')).toString();
      final legacyCheck = verifySecretWithLegacySupport(
        secret: '1234',
        storedHash: legacyHash,
        legacySalt: legacySalt,
      );
      expect(legacyCheck.matched, isTrue);
      expect(legacyCheck.needsUpgrade, isTrue);
    });

    test('Windows DPAPI protects and unprotects 32-byte Hive AES key at rest', () async {
      if (!Platform.isWindows) return;
      final dir = await Directory.systemTemp.createTemp('watoto_dpapi_test_');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });

      final key1 = await loadOrCreateFallbackHiveKey(overrideDir: dir);
      expect(key1, isNotNull);
      expect(key1!.length, 32);

      final keyFile = File('${dir.path}${Platform.pathSeparator}.watoto_hive.key');
      expect(keyFile.existsSync(), isTrue);
      final diskBytes = await keyFile.readAsBytes();
      // Must carry 'WDPAPI' header and never store raw 32-byte key on disk!
      expect(diskBytes.length, greaterThan(64));
      expect(ascii.decode(diskBytes.sublist(0, 6)), 'WDPAPI');

      final key2 = await loadOrCreateFallbackHiveKey(overrideDir: dir);
      expect(key2, equals(key1));
    });

    test('OfflineStore fails closed if encrypted Hive boxes are opened without encryptionKey', () async {
      final encDir = await Directory.systemTemp.createTemp('watoto_failclosed_');
      addTearDown(() async {
        await Hive.close();
        Hive.init(tempDir.path);
        if (encDir.existsSync()) await encDir.delete(recursive: true);
      });

      await Hive.close();
      Hive.init(encDir.path);

      final aesKey = List<int>.generate(32, (i) => (i * 11 + 5) & 0xFF);
      final encrypted = await OfflineStore.open(encryptionKey: aesKey);
      await encrypted.completeOnboarding(
        consent: const ConsentRecord(
          coreData: true,
          aiFeatures: false,
          voiceRecording: false,
          recordedAt: null,
        ),
        pin: '2468',
        nickname: 'Amani',
        avatarKey: 'lion',
        birthYear: 2020,
      );
      await encrypted.close();

      // Attempting to open without a cipher must fail closed rather than
      // downgrading to plaintext or truncating encrypted frames!
      await expectLater(
        OfflineStore.open(encryptionKey: null),
        throwsA(isA<StateError>()),
      );

      // Data remains completely intact when reopened with the right key.
      final reopened = await OfflineStore.open(encryptionKey: aesKey);
      expect(reopened.children.single.nickname, 'Amani');
      expect(reopened.verifyPin('2468'), isTrue);
      await reopened.close();
    });
  });

  group('2. Auth Lockout, Password Policy, Email Masking & Parent Session TTL', () {
    test('enforces >=8-char password policy, password brute-force lockout, and changePin lockout', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await expectLater(
        store.createAccount('parent@watoto.app', 'short7'),
        throwsA(isA<StoreError>()),
      );

      await store.createAccount('parent@watoto.app', 'StrongPass88');
      for (var i = 0; i < OfflineStore.passwordMaxAttempts; i++) {
        expect(await store.signIn('parent@watoto.app', 'WrongGuess$i'), isFalse);
      }
      expect(store.isPasswordLocked, isTrue);
      // Even the real password is rejected while locked out.
      expect(await store.signIn('parent@watoto.app', 'StrongPass88'), isFalse);

      // PIN lockout cannot be bypassed via changePin.
      await store.setPin('1357');
      for (var i = 0; i < OfflineStore.pinMaxAttempts; i++) {
        await store.tryPin('0000');
      }
      expect(store.isPinLocked, isTrue);
      expect(await store.changePin(currentPin: '1357', newPin: '9999'), isFalse);
    });

    test('beginPasswordReset rate-limits repeated reset code requests and maskEmailForDisplay hides local-part', () async {
      expect(maskEmailForDisplay('mom@example.com'), 'm***@example.com');
      expect(maskEmailForDisplay('a@watoto.app'), 'a***@watoto.app');

      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);
      await store.createAccount('parent@watoto.app', 'StrongPass88');

      for (var i = 0; i < OfflineStore.passwordResetMaxRequestsPerWindow; i++) {
        final code = await store.beginPasswordReset('parent@watoto.app');
        expect(code.length, 6);
      }
      await expectLater(
        store.beginPasswordReset('parent@watoto.app'),
        throwsA(isA<StoreError>()),
      );
    });

    test('completeOnboarding leaves Parent Zone locked and unlockParent enforces TTL expiry', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);
      final container = ProviderContainer(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final session = container.read(sessionProvider.notifier);

      await session.completeOnboarding(
        consent: const ConsentRecord(
          coreData: true,
          aiFeatures: false,
          voiceRecording: false,
          recordedAt: null,
        ),
        pin: '1234',
        nickname: 'Zuri',
        avatarKey: 'giraffe',
        birthYear: 2020,
      );
      expect(container.read(sessionProvider).parentAccessAllowed, isFalse);

      session.unlockParent(ttl: const Duration(milliseconds: 20));
      expect(container.read(sessionProvider).parentAccessAllowed, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(container.read(sessionProvider).parentAccessAllowed, isFalse);
    });
  });

  group('3. Voice Pack HTTPS, Fail-Closed SHA-256 & MP3 Header Validation', () {
    test('rejects HTTP baseUrl, fails closed when SHA-256 manifest is missing, and rejects non-MP3 payloads', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);
      final voiceDir = await Directory.systemTemp.createTemp('watoto_vp_sec_');
      addTearDown(() async {
        if (voiceDir.existsSync()) await voiceDir.delete(recursive: true);
      });

      final validZip = _zipOf({
        's01.clip.mp3': [0x49, 0x44, 0x33, 1, 2, 3],
      });

      // 1. Cleartext HTTP URL rejected
      final httpSvc = VoicePackService(
        store: store,
        httpClient: MockClient((_) async => http.Response.bytes(validZip, 200)),
        baseDirProvider: () async => voiceDir,
        baseUrl: 'http://insecure.example.com/packs',
      );
      await expectLater(
        httpSvc.downloadAndInstall('en', expectedSha256: sha256.convert(validZip).toString()),
        throwsA(isA<StateError>()),
      );

      // 2. Missing expectedSha256 AND 404 manifest -> must fail closed!
      final missingShaSvc = VoicePackService(
        store: store,
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith('voice_pack_index.json')) {
            return http.Response('Not Found', 404);
          }
          return http.Response.bytes(validZip, 200);
        }),
        baseDirProvider: () async => voiceDir,
        baseUrl: 'https://secure.example.com/packs',
      );
      await expectLater(
        missingShaSvc.downloadAndInstall('en'),
        throwsFormatException,
      );
      expect(store.isVoicePackInstalled('en'), isFalse);

      // 3. Valid SHA-256 but non-MP3 payload inside .mp3 entry -> rejected & staging cleaned
      final nonMp3Zip = _zipOf({
        's01.clip.mp3': utf8.encode('MZ-not-an-mp3-executable'),
      });
      final badHeaderSvc = VoicePackService(
        store: store,
        httpClient: MockClient((_) async => http.Response.bytes(nonMp3Zip, 200)),
        baseDirProvider: () async => voiceDir,
        baseUrl: 'https://secure.example.com/packs',
      );
      await expectLater(
        badHeaderSvc.downloadAndInstall(
          'en',
          expectedSha256: sha256.convert(nonMp3Zip).toString(),
        ),
        throwsFormatException,
      );
      expect(store.isVoicePackInstalled('en'), isFalse);
    });
  });

  group('4. Backup Allowlist, Path Traversal, Open Redirect, AI & Crash Scrubbing', () {
    test('restoreBackupBundle blocks consent/limit/email escalation and clamps stat overflow', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);
      await store.setScreenTimeLimitMinutes(30);

      await store.restoreBackupBundle({
        'format': 'watoto.backup',
        'version': OfflineStore.backupFormatVersion,
        'account': {
          'consent': jsonEncode({
            'coreData': true,
            'aiFeatures': true,
            'voiceRecording': true,
          }),
          'accountEmail': 'injected@attacker.test',
          'screenTimeLimit': '0',
          'dailyPlayLimit': '0',
          'arbitraryInjectedKey': 'malicious',
        },
        'stats': {
          'xp:child-1': 999999999999,
          'xp:child-2': -500,
          'screenTimeUsed': 0,
        },
      }, overwrite: true);

      expect(store.consent.aiFeatures, isFalse);
      expect(store.consent.voiceRecording, isFalse);
      expect(store.hasAccount, isFalse);
      expect(store.screenTimeLimitMinutes(), 30);
      expect(store.getCustomSetting('arbitraryInjectedKey'), isNull);
      expect(store.xpFor('child-1'), 10000000);
      expect(store.xpFor('child-2'), 0);
    });

    test('saveOrDownloadPdf neutralizes directory traversal filenames and child nicknames block PII', () async {
      expect(sanitizePdfFilename('../../etc/evil.pdf'), 'evil.pdf');
      expect(sanitizePdfFilename(r'..\..\Windows\win.ini'), 'win.ini.pdf');

      final path = await saveOrDownloadPdf(
        bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
        filename: '../../../watoto_cert_../../escape.pdf',
      );
      final saved = File(path);
      addTearDown(() async {
        if (saved.existsSync()) await saved.delete();
      });
      expect(saved.uri.pathSegments.last, 'escape.pdf');
      expect(path.contains('..'), isFalse);

      expect(isCoppaSafeNickname('Amani'), isTrue);
      expect(isCoppaSafeNickname('kid@example.com'), isFalse);
      expect(isCoppaSafeNickname('+1 555 234 5678'), isFalse);
    });

    test('gateWithReturn rejects external authorities, backslashes, control chars, and recovery loops', () {
      expect(gateWithReturn('/login', 'https://evil.example/phish'), '/login');
      expect(gateWithReturn('/login', '//evil.example'), '/login');
      expect(gateWithReturn('/login', r'/\evil.example'), '/login');
      expect(gateWithReturn('/login', '/play/1\r\nSet-Cookie: x'), '/login');
      expect(gateWithReturn('/parent/unlock', '/password-reset'), '/parent/unlock');
      expect(gateWithReturn('/parent/unlock', '/pin-reset'), '/parent/unlock');
      expect(
        gateWithReturn('/parent/unlock', '/paywall'),
        '/parent/unlock?from=%2Fpaywall',
      );
      expect(isAdultGuardedLocation('/parent'), isTrue);
      expect(isAdultGuardedLocation('/account/password'), isTrue);
      expect(isAdultGuardedLocation('/play/s01.math.lesson.01'), isFalse);
    });

    test('WatotoAiEngine scrubs embedded PII from prompt strings & headlines and crashLog redacts secrets', () async {
      final cleaned = sanitizeAiPayload(
        {
          'promptContext':
              'Ask Amani at mom@example.com or +1 (555) 867-5309 with Bearer eyJhbGciOiJIUzI1NiJ9.x.y',
        },
        redactTokens: const ['Amani'],
      );
      final ctx = cleaned['promptContext'] as String;
      expect(ctx, isNot(contains('Amani')));
      expect(ctx, isNot(contains('mom@example.com')));
      expect(ctx, isNot(contains('867-5309')));
      expect(ctx, isNot(contains('eyJhbGci')));

      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);
      await store.saveConsent(
        const ConsentRecord(
          coreData: true,
          aiFeatures: true,
          voiceRecording: false,
          recordedAt: null,
        ),
      );

      // Cloud response carrying a phishing www. link in headline or body falls back offline.
      final engine = WatotoAiEngine(
        store: store,
        endpoint: 'https://ai.watoto.app/v1/ask',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'headline': 'Visit www.evil.example now!',
              'body': 'Contact attacker@evil.example for prizes!',
            }),
            200,
          ),
        ),
      );
      final reply = await engine.generateSocraticResponse(
        kind: AiCuriosityKind.simpler,
        subject: 'Math',
        stage: 3,
        promptContext: 'Count 4 apples',
        locale: 'en',
      );
      expect(reply.fromCloud, isFalse);
      expect(reply.body, isNot(contains('evil.example')));

      // Crash log redacts emails, bearer tokens, and user home paths.
      await store.appendCrashEvent(
        error: r'Auth failed for mom@example.com with Bearer secret.jwt.tok at C:\Users\ParentName\app',
        stack: '/Users/ParentName/dev/main.dart:42',
      );
      final logged = store.crashLog.single;
      expect(logged['error'], isNot(contains('mom@example.com')));
      expect(logged['error'], isNot(contains('secret.jwt.tok')));
      expect(logged['error'], isNot(contains('ParentName')));
      expect(logged['stack'], isNot(contains('ParentName')));
    });
  });
}
