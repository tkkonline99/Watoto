/// Cloud progress mirror — durable offline queue that flushes to Firestore
/// when Firebase is initialized (or to the NestJS HTTP API otherwise).
///
/// Free offline launch: mirrors progress JSON into app support for reinstall
/// recovery codes. Cloud path: same ops become Firestore writes under
/// `accounts/{uid}/profiles/{profileId}/progress/{itemId}` matching
/// `backend/firestore.rules`.
library;

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/network/watoto_api.dart';
import '../../core/offline/offline_store.dart';
import '../../core/offline/sync_op.dart';
import '../../domain/models/child_profile.dart';

/// Portable family snapshot for backup / reinstall handoff.
class FamilyBackup {
  const FamilyBackup({
    required this.exportedAt,
    required this.payload,
    required this.recoveryHint,
  });

  final DateTime exportedAt;
  final Map<String, dynamic> payload;
  final String recoveryHint;

  String toJsonString() => jsonEncode({
    'v': 1,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'recoveryHint': recoveryHint,
    'payload': payload,
  });

  factory FamilyBackup.fromJsonString(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return FamilyBackup(
      exportedAt: DateTime.parse(m['exportedAt'] as String),
      recoveryHint: m['recoveryHint'] as String? ?? '',
      payload: (m['payload'] as Map).cast<String, dynamic>(),
    );
  }
}

/// Builds a parent-facing backup from the offline store.
///
/// The payload is [OfflineStore.exportBackupBundle] — the raw, restorable box
/// contents — not [OfflineStore.exportFamilyData]. Those are different jobs:
/// the family export is a readable "download my data" answer that flattens
/// progress into summaries, which is exactly what a restore cannot use. This
/// used to carry the readable one, so "backup for reinstall handoff" produced
/// a file no code could read back.
FamilyBackup buildFamilyBackup(OfflineStore store, {String? email}) {
  final hint = email ?? store.accountEmail ?? 'local-device';
  return FamilyBackup(
    exportedAt: DateTime.now().toUtc(),
    payload: store.exportBackupBundle(),
    recoveryHint: hint,
  );
}

/// Restores a [FamilyBackup] produced by [buildFamilyBackup].
///
/// Accepts either the wrapped backup envelope or a bare bundle, because a
/// parent pasting from a text file will not reliably keep the wrapper.
Future<BackupRestoreResult> restoreFamilyBackup(
  OfflineStore store,
  String raw, {
  bool overwrite = false,
}) async {
  if (raw.length > 5 * 1024 * 1024) {
    throw const FormatException('Backup file exceeds the 5 MB safety limit.');
  }
  // The export writes "<backup>\n---\n<readable json>"; take the first half.
  final head = raw.split('\n---\n').first.trim();
  final Object? decoded;
  try {
    decoded = jsonDecode(head);
  } on FormatException {
    throw const FormatException('That does not look like a Watoto backup.');
  }
  if (decoded is! Map) {
    throw const FormatException('That does not look like a Watoto backup.');
  }
  final map = decoded.cast<String, dynamic>();
  final payload = map['payload'] is Map
      ? (map['payload'] as Map).cast<String, dynamic>()
      : map;
  return store.restoreBackupBundle(payload, overwrite: overwrite);
}

/// Maps pending offline sync ops into a cloud-shaped batch (for future
/// Firestore writer / Nest batch).
List<Map<String, dynamic>> cloudProgressBatch(List<SyncOp> ops) {
  return [
    for (final op in ops)
      {
        'clientOpId': op.clientOpId,
        'type': op.opType,
        'payload': op.payload,
        'clientUpdatedAt': op.clientUpdatedAt.toUtc().toIso8601String(),
      },
  ];
}

/// Debug-only: log what would upload.
void debugLogCloudFlush(List<SyncOp> ops) {
  if (!kDebugMode) return;
  debugPrint('[cloud] would flush ${ops.length} ops');
  for (final op in ops.take(5)) {
    debugPrint('  ${op.opType} ${op.clientOpId}');
  }
}

/// Writer seam for [FirestoreSyncApi] so unit tests can inspect exact document
/// paths and payloads without requiring a live Firestore emulator.
abstract class FirestoreSyncWriter {
  Future<void> setProfile({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  });

  Future<void> setProgress({
    required String uid,
    required String profileId,
    required String itemId,
    required Map<String, Object?> data,
  });
}

/// Extended writer interface for classroom, roster, and creative state ops.
abstract class FirestoreExtendedSyncWriter extends FirestoreSyncWriter {
  Future<void> setClassroomFocus({
    required String uid,
    required String classCode,
    required String focusSubject,
  });

  Future<void> setCreativeState({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  });

  Future<void> setRosterCheckIn({
    required String uid,
    required String classCode,
    required String studentId,
    required Map<String, Object?> data,
  });

  Future<void> deleteProfile({
    required String uid,
    required String profileId,
  });
}

/// Snapshot of a single child profile and its subcollections read from Firestore.
class FirestoreRemoteProfile {
  const FirestoreRemoteProfile({
    required this.profileId,
    required this.data,
    this.progressDocs = const <String, Map<String, Object?>>{},
    this.creativeState,
  });

  final String profileId;
  final Map<String, Object?> data;
  final Map<String, Map<String, Object?>> progressDocs;
  final Map<String, Object?>? creativeState;
}

/// Reader seam for pulling remote family profiles and progress on sign-in or
/// device handoff without requiring a live Firestore emulator in unit tests.
abstract class FirestoreSyncReader {
  Future<List<FirestoreRemoteProfile>> fetchRemoteProfiles(String uid);
}

/// Production [FirestoreSyncWriter] and [FirestoreSyncReader] backed by [FirebaseFirestore].
class SdkFirestoreSyncWriter
    implements FirestoreExtendedSyncWriter, FirestoreSyncReader {
  SdkFirestoreSyncWriter({FirebaseFirestore? firestore}) {
    _firestore = firestore;
  }

  late final FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<void> setProfile({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  }) async {
    await _db
        .collection('accounts')
        .doc(uid)
        .collection('profiles')
        .doc(profileId)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> setProgress({
    required String uid,
    required String profileId,
    required String itemId,
    required Map<String, Object?> data,
  }) async {
    await _db
        .collection('accounts')
        .doc(uid)
        .collection('profiles')
        .doc(profileId)
        .collection('progress')
        .doc(itemId)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> setClassroomFocus({
    required String uid,
    required String classCode,
    required String focusSubject,
  }) async {
    await _db.collection('classrooms').doc(classCode).set({
      'classCode': classCode,
      'focusSubject': focusSubject,
      'ownerUid': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setCreativeState({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  }) async {
    await _db
        .collection('accounts')
        .doc(uid)
        .collection('profiles')
        .doc(profileId)
        .collection('creative')
        .doc('state')
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> setRosterCheckIn({
    required String uid,
    required String classCode,
    required String studentId,
    required Map<String, Object?> data,
  }) async {
    await _db
        .collection('classrooms')
        .doc(classCode)
        .collection('roster')
        .doc(studentId)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteProfile({
    required String uid,
    required String profileId,
  }) async {
    final profileRef = _db
        .collection('accounts')
        .doc(uid)
        .collection('profiles')
        .doc(profileId);
    final progressSnap = await profileRef.collection('progress').get();
    final creativeSnap = await profileRef.collection('creative').get();
    final refs = <DocumentReference<Map<String, dynamic>>>[
      for (final d in progressSnap.docs) d.reference,
      for (final d in creativeSnap.docs) d.reference,
      profileRef,
    ];
    // Firestore caps each WriteBatch at 500 operations; chunk at 400.
    for (var i = 0; i < refs.length; i += 400) {
      final batch = _db.batch();
      final end = (i + 400 < refs.length) ? i + 400 : refs.length;
      for (var j = i; j < end; j++) {
        batch.delete(refs[j]);
      }
      await batch.commit();
    }
  }

  @override
  Future<List<FirestoreRemoteProfile>> fetchRemoteProfiles(String uid) async {
    final profilesSnap = await _db
        .collection('accounts')
        .doc(uid)
        .collection('profiles')
        .get();
    final out = <FirestoreRemoteProfile>[];
    for (final doc in profilesSnap.docs) {
      final progressSnap = await doc.reference.collection('progress').get();
      final progressMap = <String, Map<String, Object?>>{
        for (final p in progressSnap.docs) p.id: p.data(),
      };
      final creativeDoc =
          await doc.reference.collection('creative').doc('state').get();
      out.add(
        FirestoreRemoteProfile(
          profileId: doc.id,
          data: doc.data(),
          progressDocs: progressMap,
          creativeState: creativeDoc.data(),
        ),
      );
    }
    return out;
  }
}

/// Firestore implementation of [SyncApi] that writes child profiles and
/// learning progress to `accounts/{uid}/profiles/{profileId}/progress/{itemId}`
/// in compliance with `backend/firestore.rules`.
class FirestoreSyncApi implements SyncApi {
  FirestoreSyncApi({
    required this.uidProvider,
    this.store,
    FirestoreSyncWriter? writer,
  }) : _writer = writer ?? SdkFirestoreSyncWriter();

  final String? Function() uidProvider;
  final OfflineStore? store;
  final FirestoreSyncWriter _writer;

  static const Set<String> forbiddenProfilePiiKeys = <String>{
    'realName',
    'email',
    'phone',
    'address',
    'geo',
    'photo',
  };

  /// Builds a Firestore-rule-compliant child profile document.
  ///
  /// Enforces `displayName` length 1..40, `ageBand` string, and strips any
  /// forbidden PII fields per `backend/firestore.rules`.
  static Map<String, Object?> buildProfileDocument({
    required String nickname,
    required String ageBand,
    required String avatarKey,
    int? xp,
    int? coins,
    int? streak,
    int? stars,
    DateTime? updatedAt,
  }) {
    final trimmed = nickname.trim();
    final safeName = trimmed.isEmpty
        ? 'Learner'
        : (trimmed.length > 40 ? trimmed.substring(0, 40) : trimmed);
    return <String, Object?>{
      'displayName': safeName,
      'ageBand': ageBand.isEmpty ? '3-5' : ageBand,
      'avatarKey': avatarKey,
      'xp': ?xp,
      'coins': ?coins,
      'streak': ?streak,
      'stars': ?stars,
      'updatedAt': Timestamp.fromDate((updatedAt ?? DateTime.now()).toUtc()),
    };
  }

  /// Extracts the Firestore `progress/{itemId}` document ID and payload from a
  /// queued [SyncOp].
  static ({String profileId, String itemId, Map<String, Object?> data})?
  mapOpToProgressDoc(SyncOp op) {
    final childId = op.payload['childId'] as String?;
    if (childId == null || childId.isEmpty) return null;
    final rawItemId =
        (op.payload['lessonId'] ??
                op.payload['quizId'] ??
                op.payload['storyId'] ??
                op.clientOpId)
            .toString();
    final itemId = rawItemId.isEmpty ? op.clientOpId : rawItemId;
    final cleanPayload = Map<String, Object?>.from(op.payload)
      ..remove('childId');
    return (
      profileId: childId,
      itemId: itemId,
      data: <String, Object?>{
        'clientOpId': op.clientOpId,
        'opType': op.opType,
        ...cleanPayload,
        'updatedAt': Timestamp.fromDate(op.clientUpdatedAt.toUtc()),
      },
    );
  }

  static String _ageBandForBirthYear(int birthYear) {
    final age = DateTime.now().year - birthYear;
    if (age <= 2) return '0-2';
    if (age <= 5) return '3-5';
    if (age <= 8) return '6-8';
    return '9-10';
  }

  static (int birthYear, AgeBand band) _birthYearFromAgeBand(String rawBand) {
    final nowYear = DateTime.now().year;
    return switch (rawBand) {
      '0-2' => (nowYear - 2, AgeBand.b0_2),
      '3-5' => (nowYear - 4, AgeBand.b3_5),
      '6-7' || '6-8' => (nowYear - 7, AgeBand.b6_8),
      '8-10' || '9-10' => (nowYear - 9, AgeBand.b9_10),
      _ => (nowYear - 5, AgeBand.b3_5),
    };
  }

  static String _isoTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is String && value.isNotEmpty) return value;
    return DateTime.now().toUtc().toIso8601String();
  }

  /// Pulls remote Firestore child profiles, mastery progress, XP/coin stats,
  /// and creative habitat items into [targetStore] using non-destructive merge
  /// semantics (`max` counters, never overwriting existing local records).
  Future<BackupRestoreResult> pullIntoStore([OfflineStore? targetStore]) async {
    final dst = targetStore ?? store;
    final uid = uidProvider();
    final reader = _writer is FirestoreSyncReader
        ? _writer as FirestoreSyncReader
        : null;
    if (dst == null || uid == null || uid.isEmpty || reader == null) {
      return const BackupRestoreResult(
        childrenRestored: 0,
        progressRestored: 0,
      );
    }

    final remoteProfiles = await reader.fetchRemoteProfiles(uid);
    if (remoteProfiles.isEmpty) {
      return const BackupRestoreResult(
        childrenRestored: 0,
        progressRestored: 0,
      );
    }

    final account = <String, String>{'onboardingComplete': 'true'};
    final progress = <String, String>{};
    final stats = <String, int>{};

    for (final remote in remoteProfiles) {
      final pid = remote.profileId;
      final nickname = (remote.data['displayName'] as String?)?.trim();
      final avatarKey = (remote.data['avatarKey'] as String?)?.trim() ?? 'lion';
      final rawBand = (remote.data['ageBand'] as String?)?.trim() ?? '3-5';
      final (birthYear, band) = _birthYearFromAgeBand(rawBand);
      final child = ChildProfile(
        id: pid,
        nickname: (nickname == null || nickname.isEmpty) ? 'Learner' : nickname,
        avatarKey: avatarKey.isEmpty ? 'lion' : avatarKey,
        birthYear: birthYear,
        ageBand: band,
      );
      account['child:$pid'] = jsonEncode(child.toJson());
      account.putIfAbsent('activeChildId', () => pid);

      final xp = (remote.data['xp'] as num?)?.toInt();
      if (xp != null && xp > 0) stats['xp:$pid'] = xp;
      final coins = (remote.data['coins'] as num?)?.toInt();
      if (coins != null && coins > 0) stats['coins:$pid'] = coins;
      final streak = (remote.data['streak'] as num?)?.toInt();
      if (streak != null && streak > 0) stats['streak:$pid'] = streak;
      final stars = (remote.data['stars'] as num?)?.toInt();
      if (stars != null && stars > 0) stats['stars:$pid'] = stars;

      for (final entry in remote.progressDocs.entries) {
        final itemId = entry.key;
        final doc = entry.value;
        final opType = (doc['opType'] as String?) ?? '';
        final iso = _isoTimestamp(doc['updatedAt']);
        if (opType == 'quiz_attempt' || doc.containsKey('quizId')) {
          final quizId = (doc['quizId'] as String?) ?? itemId;
          progress['quiz:$pid:$quizId'] = jsonEncode({
            'quizId': quizId,
            'scorePct': (doc['scorePct'] as num?)?.toInt() ?? 0,
            'passed': (doc['passed'] as bool?) ?? false,
            'stars': (doc['stars'] as num?)?.toInt() ?? 0,
            'attemptedAt': iso,
          });
        } else if (opType == 'story_read' || doc.containsKey('storyId')) {
          final storyId = (doc['storyId'] as String?) ?? itemId;
          progress['story:$pid:$storyId'] = jsonEncode({
            'storyId': storyId,
            'readAt': iso,
          });
        } else {
          final lessonId = (doc['lessonId'] as String?) ?? itemId;
          progress['lesson:$pid:$lessonId'] = jsonEncode({
            'lessonId': lessonId,
            'status': (doc['status'] as String?) ?? 'completed',
            'scorePct': (doc['scorePct'] as num?)?.toInt() ?? 100,
            'timeSpentS': (doc['timeSpentS'] as num?)?.toInt() ?? 0,
            'clientUpdatedAt': iso,
          });
        }
      }

      final creative = remote.creativeState;
      if (creative != null) {
        final habitat = creative['habitatItems'];
        if (habitat is List && habitat.isNotEmpty) {
          final encodedHabitat = jsonEncode(habitat);
          account['savanna_habitat_v1:$pid'] = encodedHabitat;
          account.putIfAbsent('savanna_habitat_v1', () => encodedHabitat);
        }
        final gallery = creative['galleryItems'];
        if (gallery is List && gallery.isNotEmpty) {
          final encodedGallery = jsonEncode(gallery);
          account['creative_gallery_v1:$pid'] = encodedGallery;
          account.putIfAbsent('creative_gallery_v1', () => encodedGallery);
        }
      }
    }

    return dst.restoreBackupBundle({
      'format': 'watoto.backup',
      'version': OfflineStore.backupFormatVersion,
      'account': account,
      'progress': progress,
      'stats': stats,
    }, overwrite: false);
  }

  @override
  Future<Map<String, String>> syncBatch(List<SyncOp> ops) async {
    final uid = uidProvider();
    if (uid == null || uid.isEmpty) {
      // Keep ops queued locally until a session is active.
      return const <String, String>{};
    }

    final localStore = store;
    if (localStore != null) {
      for (final child in localStore.children) {
        final profileDoc = buildProfileDocument(
          nickname: child.nickname,
          ageBand: _ageBandForBirthYear(child.birthYear),
          avatarKey: child.avatarKey,
          xp: localStore.xpFor(child.id),
          coins: localStore.coinsFor(child.id),
          streak: localStore.streakFor(child.id),
          stars: localStore.totalStars(child.id),
        );
        await _writer.setProfile(
          uid: uid,
          profileId: child.id,
          data: profileDoc,
        );
      }
    }

    final results = <String, String>{};
    final w = _writer;
    final ext = w is FirestoreExtendedSyncWriter ? w : null;

    for (final op in ops) {
      if (ext != null && op.opType == 'profile_delete') {
        final profileId = (op.payload['profileId'] as String?)?.trim() ?? '';
        if (profileId.isNotEmpty) {
          await ext.deleteProfile(uid: uid, profileId: profileId);
          results[op.clientOpId] = 'applied';
        } else {
          results[op.clientOpId] = 'rejected';
        }
        continue;
      }
      if (ext != null && op.opType == 'classroom_focus') {
        final code = (op.payload['classCode'] as String?)?.trim().toUpperCase() ?? '';
        final focus = (op.payload['focusSubject'] as String?)?.trim() ?? '';
        if (code.length >= 4 && code.length <= 12 && focus.isNotEmpty) {
          await ext.setClassroomFocus(
            uid: uid,
            classCode: code,
            focusSubject: focus.length > 64 ? focus.substring(0, 64) : focus,
          );
          results[op.clientOpId] = 'applied';
        } else {
          results[op.clientOpId] = 'rejected';
        }
        continue;
      }
      if (ext != null && op.opType == 'creative_state') {
        final profileId = (op.payload['profileId'] as String?)?.trim() ?? '';
        if (profileId.isNotEmpty) {
          final creativeData = <String, Object?>{
            'updatedAt': Timestamp.fromDate(op.clientUpdatedAt.toUtc()),
          };
          final habitat = op.payload['habitatItems'];
          if (habitat is List) creativeData['habitatItems'] = habitat.take(60).toList();
          final gallery = op.payload['galleryItems'];
          if (gallery is List) creativeData['galleryItems'] = gallery.take(40).toList();
          await ext.setCreativeState(
            uid: uid,
            profileId: profileId,
            data: creativeData,
          );
          results[op.clientOpId] = 'applied';
        } else {
          results[op.clientOpId] = 'rejected';
        }
        continue;
      }
      if (ext != null && op.opType == 'classroom_roster_checkin') {
        final code = (op.payload['classCode'] as String?)?.trim().toUpperCase() ?? '';
        final studentId = (op.payload['studentId'] as String?)?.trim() ?? '';
        final nickname = (op.payload['nickname'] as String?)?.trim() ?? '';
        final count = (op.payload['completedCount'] as num?)?.toInt() ?? 0;
        if (code.length >= 4 && code.length <= 12 && studentId.isNotEmpty && nickname.isNotEmpty) {
          await ext.setRosterCheckIn(
            uid: uid,
            classCode: code,
            studentId: studentId,
            data: <String, Object?>{
              'studentId': studentId,
              'nickname': nickname.length > 30 ? nickname.substring(0, 30) : nickname,
              'completedCount': count < 0 ? 0 : count,
              'accountUid': uid,
              'updatedAt': Timestamp.fromDate(op.clientUpdatedAt.toUtc()),
            },
          );
          results[op.clientOpId] = 'applied';
        } else {
          results[op.clientOpId] = 'rejected';
        }
        continue;
      }

      final mapped = mapOpToProgressDoc(op);
      if (mapped == null) {
        results[op.clientOpId] = 'rejected';
        continue;
      }
      await _writer.setProgress(
        uid: uid,
        profileId: mapped.profileId,
        itemId: mapped.itemId,
        data: mapped.data,
      );
      results[op.clientOpId] = 'applied';
    }

    return results;
  }
}

/// Bidirectional family backup & progress sync client over HTTPS (NestJS or
/// Firebase Cloud Functions / Firestore REST).
class CloudSyncClient {
  CloudSyncClient({
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client(),
       baseUrl =
           baseUrl ??
           const String.fromEnvironment(
             'WATOTO_API_URL',
             defaultValue: 'http://localhost:3000/v1',
           );

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  /// Uploads a portable [FamilyBackup] snapshot for [uid] so another device
  /// signed into the same parent account can pull and merge it.
  Future<bool> pushFamilySnapshot(
    OfflineStore store, {
    required String uid,
    required String idToken,
    String? email,
  }) async {
    if (!kDebugMode && !baseUrl.startsWith('https://')) {
      return false;
    }
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) return false;
    final encodedUid = Uri.encodeComponent(cleanUid);
    final backup = buildFamilyBackup(store, email: email);
    final res = await _client
        .put(
          Uri.parse('$baseUrl/accounts/$encodedUid/backup'),
          headers: {
            'content-type': 'application/json',
            'authorization': 'Bearer $idToken',
          },
          body: backup.toJsonString(),
        )
        .timeout(timeout);
    return res.statusCode >= 200 && res.statusCode < 300;
  }

  /// Pulls the latest cloud [FamilyBackup] for [uid] and merges it
  /// non-destructively into [store].
  Future<BackupRestoreResult> pullAndMergeSnapshot(
    OfflineStore store, {
    required String uid,
    required String idToken,
  }) async {
    if (!kDebugMode && !baseUrl.startsWith('https://')) {
      throw StateError('HTTPS is required for cloud backup restore in non-debug builds.');
    }
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'Must not be empty');
    }
    final encodedUid = Uri.encodeComponent(cleanUid);
    final res = await _client
        .get(
          Uri.parse('$baseUrl/accounts/$encodedUid/backup'),
          headers: {
            'accept': 'application/json',
            'authorization': 'Bearer $idToken',
          },
        )
        .timeout(timeout);
    if (res.statusCode == 404) {
      return const BackupRestoreResult(
        childrenRestored: 0,
        progressRestored: 0,
      );
    }
    if (res.statusCode >= 300) {
      throw StateError('Cloud snapshot fetch failed (${res.statusCode})');
    }
    return restoreFamilyBackup(store, res.body, overwrite: false);
  }
}
