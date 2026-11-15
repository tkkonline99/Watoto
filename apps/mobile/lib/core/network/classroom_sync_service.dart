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
    if (normalized.length < 4 || focusSubject.trim().isEmpty) return;

    await _store.enqueueCustomSync('classroom_focus', {
      'classCode': normalized,
      'focusSubject': focusSubject.trim(),
    });

    if (!_firebaseReady) return;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      await FirebaseFirestore.instance
          .collection('classrooms')
          .doc(normalized)
          .set({
        'classCode': normalized,
        'focusSubject': focusSubject.trim(),
        'ownerUid': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Offline / permission errors stay safely queued in OfflineStore.
    }
  }

  /// Pulls the latest focus subject for [classCode] from Firestore if online,
  /// updating local `classroom_focus_v1` when found. Returns the subject or null.
  Future<String?> pullClassroomFocus(String classCode) async {
    final normalized = classCode.trim().toUpperCase();
    if (normalized.length < 4 || !_firebaseReady) return null;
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
    if (profileId.trim().isEmpty) return;
    final payload = <String, dynamic>{'profileId': profileId};
    if (habitatItems != null) payload['habitatItems'] = habitatItems;
    if (galleryItems != null) payload['galleryItems'] = galleryItems;

    await _store.enqueueCustomSync('creative_state', payload);

    if (!_firebaseReady) return;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final cloudData = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (habitatItems != null) cloudData['habitatItems'] = habitatItems;
      if (galleryItems != null) cloudData['galleryItems'] = galleryItems;
      await FirebaseFirestore.instance
          .collection('accounts')
          .doc(uid)
          .collection('profiles')
          .doc(profileId)
          .collection('creative')
          .doc('state')
          .set(cloudData, SetOptions(merge: true));
    } catch (_) {
      // Offline: queued in OfflineStore.
    }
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
    if (normalized.length < 4 || studentId.trim().isEmpty || nickname.trim().isEmpty) {
      return;
    }
    await _store.enqueueCustomSync('classroom_roster_checkin', {
      'classCode': normalized,
      'studentId': studentId,
      'nickname': nickname.trim(),
      'completedCount': completedCount,
    });
    if (!_firebaseReady) return;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      await FirebaseFirestore.instance
          .collection('classrooms')
          .doc(normalized)
          .collection('roster')
          .doc(studentId)
          .set({
        'studentId': studentId,
        'nickname': nickname.trim(),
        'completedCount': completedCount,
        'accountUid': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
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
