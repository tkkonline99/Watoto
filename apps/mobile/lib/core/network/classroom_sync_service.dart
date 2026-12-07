import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../offline/offline_store.dart';

/// Offline-first sync helper for Classroom Mode (class code + focus subject)
/// and Creative / Habitat state (Savanna Habitat items + Creative Sandbox gallery).
///
/// Always queues an offline [SyncOp] in [OfflineStore] so changes survive
/// restarts without network, and best-effort mirrors to Firestore when
/// Firebase is initialized and an account is signed in.
class ClassroomSyncService {
  const ClassroomSyncService(this._store);

  final OfflineStore _store;

  bool get _firebaseReady {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Pushes the teacher's active [classCode] and [focusSubject] locally to the
  /// sync queue and best-effort to `classrooms/{classCode}`.
  Future<void> pushClassroomFocus({
    required String classCode,
    required String focusSubject,
  }) async {
    final normalized = classCode.trim().toUpperCase();
    final safeFocus = focusSubject.trim();
    if (normalized.length < 4 || normalized.length > 12 || safeFocus.isEmpty) {
      return;
    }
    final cappedFocus =
        safeFocus.length > 64 ? safeFocus.substring(0, 64) : safeFocus;

    if (_firebaseReady) {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null && !user.isAnonymous) {
          await FirebaseFirestore.instance
              .collection('classrooms')
              .doc(normalized)
              .set({
            'classCode': normalized,
            'focusSubject': cappedFocus,
            'ownerUid': user.uid,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          return;
        }
      } catch (_) {
        // Fall through to durable offline sync queue.
      }
    }

    await _store.enqueueCustomSync('classroom_focus', {
      'classCode': normalized,
      'focusSubject': cappedFocus,
    });
  }

  /// Pulls the latest focus subject for [classCode] from Firestore if online,
  /// updating local `classroom_focus_v1` when found. Returns the subject or null.
  Future<String?> pullClassroomFocus(String classCode) async {
    final normalized = classCode.trim().toUpperCase();
    if (normalized.length < 4 || normalized.length > 12 || !_firebaseReady) {
      return null;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('classrooms')
          .doc(normalized)
          .get();
      final focus = snap.data()?['focusSubject'];
      if (focus is String && focus.isNotEmpty) {
        await _store.setCustomSetting('classroom_focus_v1', focus);
        return focus;
      }
    } catch (_) {
      // Offline: keep existing local focus.
    }
    return null;
  }

  /// Queues and best-effort mirrors [habitatItems] and/or [galleryItems] for
  /// [profileId] under `accounts/{uid}/profiles/{profileId}/creative/state`.
  Future<void> pushCreativeState({
    required String profileId,
    List<Map<String, dynamic>>? habitatItems,
    List<Map<String, dynamic>>? galleryItems,
  }) async {
    final pid = profileId.trim();
    if (pid.isEmpty) return;
    final cappedHabitat = habitatItems?.take(60).toList();
    final cappedGallery = galleryItems?.take(40).toList();

    if (_firebaseReady) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          final cloudData = <String, dynamic>{
            'updatedAt': FieldValue.serverTimestamp(),
          };
          if (cappedHabitat != null) cloudData['habitatItems'] = cappedHabitat;
          if (cappedGallery != null) cloudData['galleryItems'] = cappedGallery;
          await FirebaseFirestore.instance
              .collection('accounts')
              .doc(uid)
              .collection('profiles')
              .doc(pid)
              .collection('creative')
              .doc('state')
              .set(cloudData, SetOptions(merge: true));
          return;
        }
      } catch (_) {
        // Fall through to durable offline sync queue.
      }
    }

    final payload = <String, dynamic>{'profileId': pid};
    if (cappedHabitat != null) payload['habitatItems'] = cappedHabitat;
    if (cappedGallery != null) payload['galleryItems'] = cappedGallery;
    await _store.enqueueCustomSync('creative_state', payload);
  }

  /// Pushes a student's non-PII check-in (`nickname`, `completedCount`) to
  /// `classrooms/{classCode}/roster/{studentId}` and queues an offline op.
  Future<void> pushRosterCheckIn({
    required String classCode,
    required String studentId,
    required String nickname,
    required int completedCount,
  }) async {
    final normalized = classCode.trim().toUpperCase();
    final sid = studentId.trim();
    final rawName = nickname.trim();
    if (normalized.length < 4 ||
        normalized.length > 12 ||
        sid.isEmpty ||
        rawName.isEmpty) {
      return;
    }
    final safeName =
        rawName.length > 30 ? rawName.substring(0, 30) : rawName;
    final safeCount = completedCount < 0 ? 0 : completedCount;

    if (_firebaseReady) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          await FirebaseFirestore.instance
              .collection('classrooms')
              .doc(normalized)
              .collection('roster')
              .doc(sid)
              .set({
            'studentId': sid,
            'nickname': safeName,
            'completedCount': safeCount,
            'accountUid': uid,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          return;
        }
      } catch (_) {
        // Fall through to durable offline sync queue.
      }
    }

    await _store.enqueueCustomSync('classroom_roster_checkin', {
      'classCode': normalized,
      'studentId': sid,
      'nickname': safeName,
      'completedCount': safeCount,
    });
  }

  /// Fetches remote student check-ins for [classCode] when online.
  Future<List<({String studentId, String nickname, int completedCount})>>
      fetchClassroomRoster(String classCode) async {
    final normalized = classCode.trim().toUpperCase();
    if (normalized.length < 4 || !_firebaseReady) return const [];
    try {
      final snap = await FirebaseFirestore.instance
          .collection('classrooms')
          .doc(normalized)
          .collection('roster')
          .limit(60)
          .get();
      return [
        for (final doc in snap.docs)
          (
            studentId: (doc.data()['studentId'] as String?) ?? doc.id,
            nickname: (doc.data()['nickname'] as String?) ?? 'Learner',
            completedCount:
                (doc.data()['completedCount'] as num?)?.toInt() ?? 0,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Live Firestore stream of student check-ins for [classCode] when online.
  Stream<List<({String studentId, String nickname, int completedCount})>>
      watchClassroomRoster(String classCode) {
    final normalized = classCode.trim().toUpperCase();
    if (normalized.length < 4 || !_firebaseReady) {
      return const Stream.empty();
    }
    return FirebaseFirestore.instance
        .collection('classrooms')
        .doc(normalized)
        .collection('roster')
        .limit(60)
        .snapshots()
        .map(
          (snap) => [
            for (final doc in snap.docs)
              (
                studentId: (doc.data()['studentId'] as String?) ?? doc.id,
                nickname: (doc.data()['nickname'] as String?) ?? 'Learner',
                completedCount:
                    (doc.data()['completedCount'] as num?)?.toInt() ?? 0,
              ),
          ],
        );
  }
}
