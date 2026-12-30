import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/gamification/badge_stats_source.dart';
import '../../features/gamification/daily_challenge.dart';
import '../../features/gamification/economy.dart';
import '../../features/gamification/reward_outcome.dart';
import '../../features/gamification/rewards.dart';
import '../../features/gamification/stars.dart';
import '../../features/gamification/today_quest.dart';
import '../../features/lesson_player/lesson_models.dart';
import '../../features/library/library_models.dart';
import '../../features/library/library_repository.dart';
import '../../features/onboarding/consent.dart';
import '../../features/profiles/child_profile.dart';
import '../../features/quiz/quiz_models.dart';
import '../../data/cloud/cloud_sync.dart';
import '../../features/auth/auth_service.dart';
import '../../firebase/firebase_bootstrap.dart';
import '../analytics/analytics.dart';
import '../network/watoto_api.dart';
import 'offline_store.dart';
import 'sync_engine.dart';

// OfflineStore's facets live in part files as extensions, and an
// extension is only in scope where its library is imported. Most of the
// app reaches the store through this file, so re-export it here rather
// than add an import line to every caller.
export 'offline_store.dart';

/// Opened during bootstrap (main.dart) and injected via override so widget
/// tests can supply an in-memory store.
final offlineStoreProvider = Provider<OfflineStore>(
  (_) =>
      throw StateError('offlineStoreProvider must be overridden at bootstrap'),
);

final syncApiProvider = Provider<SyncApi>((ref) {
  final auth = ref.watch(authServiceProvider);
  final store = ref.watch(offlineStoreProvider);
  if (isFirebaseInitialized) {
    return FirestoreSyncApi(
      uidProvider: () => auth.current?.uid,
      store: store,
    );
  }
  return WatotoApi(
    deviceId: store.deviceId,
    tokenProvider: ({bool forceRefresh = false}) =>
        auth.getIdToken(forceRefresh: forceRefresh),
  );
});

final syncEngineProvider = Provider<SyncEngine>(
  (ref) =>
      SyncEngine(ref.watch(offlineStoreProvider), ref.watch(syncApiProvider)),
);

// --------------------------------------------------------------- session

/// Navigation-relevant session state. Drives the router guards
/// (docs/05 §5.4). `parentUnlocked` is in-memory only and resets on restart.
class SessionState {
  const SessionState({
    required this.onboardingComplete,
    required this.activeChildId,
    required this.parentUnlocked,
    required this.loggedIn,
    required this.authenticated,
    required this.profilesRev,
    this.parentUnlockedUntil,
  });

  /// Auto-lock window for an unlocked Parent Zone session (zero pending Timers).
  static const Duration parentUnlockTtl = Duration(minutes: 5);

  final bool onboardingComplete;
  final String? activeChildId;
  final bool parentUnlocked;
  final DateTime? parentUnlockedUntil;
  final bool loggedIn; // a parent account session is active
  final int profilesRev; // bumps when the set of profiles changes

  /// Whether the family has passed `/login` in this run.
  final bool authenticated;

  /// Whether the Parent Zone is open right now and within its TTL window.
  bool get parentAccessAllowed {
    if (!parentUnlocked) return false;
    final until = parentUnlockedUntil;
    if (until != null && DateTime.now().isAfter(until)) {
      return false;
    }
    return true;
  }

  SessionState _copy({
    bool? onboardingComplete,
    Object? activeChildId = _unset,
    bool? parentUnlocked,
    Object? parentUnlockedUntil = _unset,
    bool? loggedIn,
    bool? authenticated,
    int? profilesRev,
  }) => SessionState(
    onboardingComplete: onboardingComplete ?? this.onboardingComplete,
    activeChildId: activeChildId == _unset
        ? this.activeChildId
        : activeChildId as String?,
    parentUnlocked: parentUnlocked ?? this.parentUnlocked,
    parentUnlockedUntil: parentUnlockedUntil == _unset
        ? this.parentUnlockedUntil
        : parentUnlockedUntil as DateTime?,
    loggedIn: loggedIn ?? this.loggedIn,
    authenticated: authenticated ?? this.authenticated,
    profilesRev: profilesRev ?? this.profilesRev,
  );

  static const _unset = Object();
}

class SessionController extends StateNotifier<SessionState> {
  SessionController(
    this._store,
    this._analytics, [
    this._auth,
    this._syncApi,
  ])
    : super(
        SessionState(
          onboardingComplete: _store.onboardingComplete,
          activeChildId: _store.activeChildId,
          parentUnlocked: false,
          // Both read the store's *in-memory* session, so a fresh launch is
          // always signed out; they only carry over if this controller is
          // rebuilt while a session is already running.
          loggedIn: _store.isLoggedIn,
          authenticated: _store.isLoggedIn,
          profilesRev: 0,
        ),
      );

  final OfflineStore _store;
  final AnalyticsService _analytics;
  final AuthService? _auth;
  final SyncApi? _syncApi;

  Future<ChildProfile> completeOnboarding({
    required ConsentRecord consent,
    String? pin,
    String? accountEmail,
    String? accountPassword,
    required String nickname,
    required String avatarKey,
    required int birthYear,
  }) async {
    final child = await _store.completeOnboarding(
      consent: consent,
      pin: pin,
      accountEmail: accountEmail,
      accountPassword: accountPassword,
      nickname: nickname,
      avatarKey: avatarKey,
      birthYear: birthYear,
    );
    if (accountEmail != null &&
        accountPassword != null &&
        isFirebaseInitialized &&
        _auth != null) {
      try {
        await _auth.signUpParent(
          email: accountEmail,
          password: accountPassword,
          consent: consent.coreData,
        );
      } catch (_) {
        // Keep offline session active if cloud registration is temporarily unreachable.
      }
    } else if (consent.coreData && _auth != null) {
      unawaited(() async {
        try {
          await _auth.ensureAnonymousSession();
        } on Object {
          // Offline fallback.
        }
      }());
    }
    state = state._copy(
      onboardingComplete: true,
      activeChildId: child.id,
      loggedIn: accountEmail != null,
      // Onboarding lands directly on ChildHomeScreen ('/'), so keep the Parent
      // Zone locked until a grown-up explicitly unlocks it via PIN/password.
      parentUnlocked: false,
      parentUnlockedUntil: null,
      authenticated: true,
      profilesRev: state.profilesRev + 1,
    );
    // Activation is the funnel step that matters most; no PII in the params.
    _analytics.log(AnalyticsEvents.onboardingComplete, {
      'authMode': accountEmail != null ? 'account' : 'pin',
      'ageBand': _ageBandOf(birthYear),
    });
    return child;
  }

  /// Coarse age bucket — never the birth year itself, which is child PII.
  static String _ageBandOf(int birthYear) {
    final age = DateTime.now().year - birthYear;
    if (age <= 2) return '0-2';
    if (age <= 5) return '3-5';
    if (age <= 8) return '6-8';
    return '9-10';
  }

  /// Creates a local parent account and starts the session. Grants no Parent
  /// Zone access of its own — the only caller is already inside it.
  Future<void> createAccount(String email, String password) async {
    await _store.createAccount(email, password);
    if (isFirebaseInitialized && _auth != null) {
      try {
        await _auth.signUpParent(
          email: email,
          password: password,
          consent: _store.consent.coreData,
        );
      } catch (_) {
        // Keep offline session active if network/cloud auth is temporarily unavailable.
      }
    }
    state = state._copy(loggedIn: true, authenticated: true);
  }

  /// Signs in to the local account at the front door (or provisions and pulls
  /// the family's cloud state when signing into Firebase on a new device);
  /// returns false on a credential mismatch. Opens the app, **not** the Parent Zone.
  Future<bool> signIn(String email, String password) async {
    var ok = await _store.signIn(email, password);
    var pulledCloud = false;
    if (ok) {
      if (isFirebaseInitialized && _auth != null) {
        try {
          await _auth.signInParent(email: email, password: password);
          final api = _syncApi;
          if (api is FirestoreSyncApi) {
            final restored = await api.pullIntoStore(_store);
            pulledCloud = !restored.isEmpty;
          }
        } catch (_) {}
      }
    } else if (!_store.hasAccount && isFirebaseInitialized && _auth != null) {
      // Reinstall / second-device sign-in: verify via Firebase Auth first,
      // persist local encrypted credentials, and pull Firestore profiles/progress.
      try {
        await _auth.signInParent(email: email, password: password);
        await _store.createAccount(email, password);
        ok = true;
        final api = _syncApi;
        if (api is FirestoreSyncApi) {
          final restored = await api.pullIntoStore(_store);
          pulledCloud = !restored.isEmpty;
        }
      } catch (_) {
        ok = false;
      }
    }
    if (ok) {
      state = state._copy(
        onboardingComplete: _store.onboardingComplete,
        activeChildId: _store.activeChildId,
        loggedIn: true,
        authenticated: true,
        profilesRev: pulledCloud ? state.profilesRev + 1 : state.profilesRev,
      );
    }
    return ok;
  }

  /// A PIN family passing the front door. Same rule as [signIn]: it opens the
  /// app for the run and nothing more.
  void authenticateWithPin() => state = state._copy(authenticated: true);

  /// Ends the run's session completely — account *and* PIN unlock *and* the
  /// login gate. The next screen the family sees is `/login`.
  Future<void> logOut() async {
    if (isFirebaseInitialized && _auth != null) {
      try {
        await _auth.signOut();
      } catch (_) {}
    }
    await _store.signOut();
    state = state._copy(
      loggedIn: false,
      parentUnlocked: false,
      parentUnlockedUntil: null,
      authenticated: false,
    );
  }

  /// Erases the account and every trace of the family from cloud (when Firebase
  /// is active) and this device, then resets the session to first-run.
  Future<void> deleteAccount() async {
    if (isFirebaseInitialized && _auth != null) {
      try {
        await _auth.requestAccountDeletion();
        await _auth.signOut();
      } catch (_) {
        // Always complete local erasure even if offline.
      }
    }
    await _store.deleteAccountAndAllData();
    state = SessionState(
      onboardingComplete: false,
      activeChildId: null,
      parentUnlocked: false,
      loggedIn: false,
      authenticated: false,
      profilesRev: state.profilesRev + 1,
    );
  }

  Future<ChildProfile> addChild({
    required String nickname,
    required String avatarKey,
    required int birthYear,
  }) async {
    final child = await _store.addChild(
      nickname: nickname,
      avatarKey: avatarKey,
      birthYear: birthYear,
    );
    state = state._copy(profilesRev: state.profilesRev + 1);
    return child;
  }

  Future<void> selectChild(String id) async {
    await _store.setActiveChild(id);
    state = state._copy(activeChildId: id);
  }

  /// Return to the "who's learning?" picker.
  void switchChild() => state = state._copy(activeChildId: null);

  Future<void> saveConsent(ConsentRecord consent) async {
    await _store.saveConsent(consent);
    state = state._copy(); // nudge listeners
  }

  /// A grown-up has re-proved themselves at the Parent Zone gate. Also implies
  /// authentication — they just typed the credential the front door asks for.
  void unlockParent({Duration ttl = SessionState.parentUnlockTtl}) {
    _analytics.log(AnalyticsEvents.parentUnlock);
    state = state._copy(
      parentUnlocked: true,
      parentUnlockedUntil: DateTime.now().add(ttl),
      authenticated: true,
    );
  }

  void lockParent() => state = state._copy(
    parentUnlocked: false,
    parentUnlockedUntil: null,
  );

  /// Bumps [profilesRev] so avatar/equip changes refresh home/picker.
  void touchProfiles() =>
      state = state._copy(profilesRev: state.profilesRev + 1);

  /// Bumps session so entitlement listeners rebuild after a purchase.
  void touchSession() => state = state._copy();
}

final sessionProvider = StateNotifierProvider<SessionController, SessionState>(
  (ref) => SessionController(
    ref.watch(offlineStoreProvider),
    ref.watch(analyticsProvider),
    ref.watch(authServiceProvider),
    ref.watch(syncApiProvider),
  ),
);

/// The currently-selected child profile, or null at the picker.
final activeChildProvider = Provider<ChildProfile?>((ref) {
  final id = ref.watch(sessionProvider.select((s) => s.activeChildId));
  if (id == null) return null;
  ref.watch(sessionProvider.select((s) => s.profilesRev));
  return ref.watch(offlineStoreProvider).childById(id);
});

final childrenProvider = Provider<List<ChildProfile>>((ref) {
  ref.watch(sessionProvider.select((s) => s.profilesRev));
  return ref.watch(offlineStoreProvider).children;
});

/// Bumped after every economy write so UI always re-reads the store (single
/// source of truth — no desynced StateProvider snapshots).
final economyTickProvider = StateProvider<int>((ref) => 0);

/// XP balance for the active child (store-backed, reactive via [economyTickProvider]).
final xpProvider = Provider<int>((ref) {
  ref.watch(economyTickProvider);
  final id = ref.watch(sessionProvider.select((s) => s.activeChildId));
  if (id == null) return 0;
  return ref.watch(offlineStoreProvider).xpFor(id);
});

/// Daily-learning streak for the active child.
final streakProvider = Provider<int>((ref) {
  ref.watch(economyTickProvider);
  final id = ref.watch(sessionProvider.select((s) => s.activeChildId));
  if (id == null) return 0;
  return ref.watch(offlineStoreProvider).streakFor(id);
});

/// Coin balance for the active child.
final coinsProvider = Provider<int>((ref) {
  ref.watch(economyTickProvider);
  final id = ref.watch(sessionProvider.select((s) => s.activeChildId));
  if (id == null) return 0;
  return ref.watch(offlineStoreProvider).coinsFor(id);
});

/// Lifetime stars for the active child (quiz quality).
final starsProvider = Provider<int>((ref) {
  ref.watch(economyTickProvider);
  final id = ref.watch(sessionProvider.select((s) => s.activeChildId));
  if (id == null) return 0;
  return ref.watch(offlineStoreProvider).totalStars(id);
});

/// Bumps when screen-time settings or usage change so the soft-lock rebuilds.
final screenTimeTickProvider = StateProvider<int>((ref) => 0);

/// Newly earned badges since last home visit (ids). Cleared after toast.
final pendingBadgeToastProvider = StateProvider<List<String>>((ref) => []);

/// Level the child just reached (0 = none). Cleared after toast.
final pendingLevelUpProvider = StateProvider<int>((ref) => 0);

// --------------------------------------------------------------- learning

final learningServiceProvider = Provider<LearningService>(LearningService.new);

/// Single entry point for "the child finished something": persists locally for
/// the active child, updates balances, and kicks a best-effort sync — the UI
/// never waits on the network.
class LearningService {
  LearningService(this._ref);

  final Ref _ref;

  AnalyticsService get _analytics => _ref.read(analyticsProvider);

  Future<void> completeLesson(
    LessonBody lesson, {
    required int scorePct,
    required int timeSpentS,
  }) async {
    final childId = _ref.read(sessionProvider).activeChildId;
    if (childId == null) return;
    final store = _ref.read(offlineStoreProvider);
    await store.recordLessonCompleted(
      childId: childId,
      lessonId: lesson.id,
      scorePct: scorePct,
      timeSpentS: timeSpentS,
      xpEarned: lesson.completion.xp,
    );
    _analytics.log(AnalyticsEvents.lessonComplete, {
      'source': 'player',
      'scorePct': scorePct,
      'timeSpentS': timeSpentS,
    });
    _afterWrite(store, childId);
  }

  Future<void> completeQuiz(
    QuizBody quiz, {
    required List<int> selected,
    required QuizGrade grade,
    required int durationS,
  }) async {
    final childId = _ref.read(sessionProvider).activeChildId;
    if (childId == null) return;
    final store = _ref.read(offlineStoreProvider);
    await store.recordQuizAttempt(
      childId: childId,
      quizId: quiz.id,
      scorePct: grade.scorePct,
      passed: grade.passed,
      answers: [
        for (var i = 0; i < selected.length; i++)
          {'questionId': quiz.questions[i].id, 'selectedIndex': selected[i]},
      ],
      durationS: durationS,
      xpEarned: grade.xp,
    );
    _analytics.log(AnalyticsEvents.quizComplete, {
      'source': 'player',
      'scorePct': grade.scorePct,
      'passed': grade.passed,
      'durationS': durationS,
    });
    _afterWrite(store, childId);
  }

  // --- Playable content library (content/watoto_content_library.json) ---

  /// [scorePct] and [mistakes] describe how the run actually went. They used
  /// to be hardcoded to a perfect 100/0, which meant the adaptive engine saw
  /// every child as flying and pushed everyone up a stage.
  ///
  /// [graded] is false for lessons with nothing a child can get wrong (all
  /// "tap the picture" steps). Those still complete and still pay out, but
  /// they contribute no difficulty signal — a run that cannot be failed is not
  /// evidence the child found it easy.
  Future<void> completeLibraryLesson(
    LibraryItem item, {
    required int timeSpentS,
    int scorePct = 100,
    int mistakes = 0,
    int stars = 0,
    bool graded = false,
  }) async {
    final childId = _ref.read(sessionProvider).activeChildId;
    if (childId == null) return;
    final store = _ref.read(offlineStoreProvider);
    final firstInSubject = await _firstTimeInSubject(store, childId, item);
    await store.recordLessonCompleted(
      childId: childId,
      lessonId: item.id,
      scorePct: scorePct,
      timeSpentS: timeSpentS,
      xpEarned: item.xp,
    );
    final coins = await store.grantCoins(childId, coinsLesson);
    await store.setLastPlayed(
      childId: childId,
      itemId: item.id,
      stage: item.stage,
      subject: item.subject,
    );
    await store.addScreenTimeSeconds(timeSpentS);
    final daily = await _maybeDailyChallengeBonus(store, childId, item.id);
    if (graded) {
      await store.recordAttemptOutcome(
        childId: childId,
        scorePct: scorePct,
        retries: mistakes,
        itemId: item.id,
        type: item.type.name,
        subject: item.subject,
        stage: item.stage,
      );
    }
    _analytics.log(AnalyticsEvents.lessonComplete, {
      'stage': item.stage,
      'scorePct': scorePct,
      'timeSpentS': timeSpentS,
      'graded': graded,
      'firstInSubject': firstInSubject,
    });
    if (daily.triggered) {
      _analytics.log(AnalyticsEvents.dailyChallengeComplete, {
        'stage': item.stage,
      });
    }
    _afterWrite(
      store,
      childId,
      xp: item.xp + daily.bonusXp,
      coins: coins + daily.bonusCoins,
      stars: stars,
      firstInSubject: firstInSubject,
    );
  }

  /// Whether this child has finished anything in [item]'s subject before —
  /// used to make a first step into a new subject feel like one. Records the
  /// subject as visited on the way out.
  Future<bool> _firstTimeInSubject(
    OfflineStore store,
    String childId,
    LibraryItem item,
  ) async {
    final seen = store.hasCompletedAnyInSubject(childId, item.subject);
    if (!seen) await store.markSubjectCompleted(childId, item.subject);
    return !seen;
  }

  Future<void> completeLibraryQuiz(
    LibraryItem item, {
    required int scorePct,
    required bool passed,
    required List<Map<String, dynamic>> answers,
    required int durationS,
    int retries = 0,
  }) async {
    final childId = _ref.read(sessionProvider).activeChildId;
    if (childId == null) return;
    final store = _ref.read(offlineStoreProvider);
    final stars = starsFromScorePct(scorePct);
    final firstInSubject = await _firstTimeInSubject(store, childId, item);
    await store.recordQuizAttempt(
      childId: childId,
      quizId: item.id,
      scorePct: scorePct,
      passed: passed,
      answers: answers,
      durationS: durationS,
      xpEarned: passed ? item.xp : 0,
      stars: stars,
    );
    var coins = 0;
    var bonusXp = 0;
    var dailyTriggered = false;
    if (passed) {
      coins = await store.grantCoins(childId, coinsQuizPass);
      final daily = await _maybeDailyChallengeBonus(store, childId, item.id);
      coins += daily.bonusCoins;
      bonusXp = daily.bonusXp;
      dailyTriggered = daily.triggered;
    }
    await store.setLastPlayed(
      childId: childId,
      itemId: item.id,
      stage: item.stage,
      subject: item.subject,
    );
    await store.addScreenTimeSeconds(durationS);
    await store.recordAttemptOutcome(
      childId: childId,
      scorePct: scorePct,
      retries: retries,
      itemId: item.id,
      type: item.type.name,
      subject: item.subject,
      stage: item.stage,
    );
    _analytics.log(AnalyticsEvents.quizComplete, {
      'stage': item.stage,
      'scorePct': scorePct,
      'passed': passed,
      'retries': retries,
      'durationS': durationS,
    });
    if (dailyTriggered) {
      _analytics.log(AnalyticsEvents.dailyChallengeComplete, {
        'stage': item.stage,
      });
    }
    _afterWrite(
      store,
      childId,
      xp: passed ? item.xp + bonusXp : 0,
      coins: coins,
      stars: stars,
      firstInSubject: passed && firstInSubject,
    );
  }

  Future<void> completeLibraryStory(
    LibraryItem item, {
    int? durationS,
  }) async {
    final childId = _ref.read(sessionProvider).activeChildId;
    if (childId == null) return;
    final store = _ref.read(offlineStoreProvider);
    final alreadyRead = store.hasReadStory(childId, item.id);
    final firstInSubject = await _firstTimeInSubject(store, childId, item);
    await store.recordStoryRead(
      childId: childId,
      storyId: item.id,
      xpEarned: item.xp,
    );
    final grantedXp = alreadyRead ? 0 : item.xp;
    var coins = alreadyRead ? 0 : await store.grantCoins(childId, coinsStory);
    await store.setLastPlayed(
      childId: childId,
      itemId: item.id,
      stage: item.stage,
      subject: item.subject,
    );
    final spentS = durationS ?? (item.pages.length * 15).clamp(20, 300);
    await store.addScreenTimeSeconds(spentS);
    final daily = await _maybeDailyChallengeBonus(store, childId, item.id);
    coins += daily.bonusCoins;
    _analytics.log(AnalyticsEvents.storyComplete, {
      'stage': item.stage,
      'firstInSubject': firstInSubject,
    });
    if (daily.triggered) {
      _analytics.log(AnalyticsEvents.dailyChallengeComplete, {
        'stage': item.stage,
      });
    }
    _afterWrite(
      store,
      childId,
      xp: grantedXp + daily.bonusXp,
      coins: coins,
      firstInSubject: !alreadyRead && firstInSubject,
    );
  }

  /// If [itemId] is today's daily challenge, grant the once-per-day bonus XP
  /// and coins.
  Future<({bool triggered, int bonusXp, int bonusCoins})>
  _maybeDailyChallengeBonus(
    OfflineStore store,
    String childId,
    String itemId,
  ) async {
    const none = (triggered: false, bonusXp: 0, bonusCoins: 0);
    if (store.isDailyChallengeDone(childId)) return none;
    final child = store.childById(childId);
    if (child == null) return none;
    final lib = await _ref.read(libraryProvider.future);
    if (!isTodaysChallengeItem(
      itemId: itemId,
      child: child,
      store: store,
      library: lib,
    )) {
      return none;
    }
    final bonusXp = await store.markDailyChallengeDone(childId, itemId);
    if (bonusXp <= 0) return none;
    final bonusCoins = await store.grantCoins(childId, coinsDailyChallenge);
    return (triggered: true, bonusXp: bonusXp, bonusCoins: bonusCoins);
  }

  void _afterWrite(
    OfflineStore store,
    String childId, {
    int xp = 0,
    int coins = 0,
    int stars = 0,
    bool firstInSubject = false,
  }) {
    final totalXp = store.xpFor(childId);
    final level = levelForXp(totalXp);
    final prevLevel = store.lastKnownLevel(childId);
    var levelUp = 0;
    if (level > prevLevel) {
      unawaited(store.setLastKnownLevel(childId, level));
      _ref.read(pendingLevelUpProvider.notifier).state = level;
      levelUp = level;
      _analytics.log(AnalyticsEvents.levelUp, {'level': level});
    }

    // Exactly-crossing the daily goal is the "quest done" moment; later
    // completions the same day must not re-fire it.
    final quest = todayQuestFor(store, childId);
    if (quest.done == quest.goal) {
      _analytics.log(AnalyticsEvents.questComplete, {'goal': quest.goal});
    }

    final streak = store.streakFor(childId);
    final stats = badgeStatsFor(store, childId);
    final earned = earnedBadges(stats).map((b) => b.id).toSet();
    final seen = store.seenBadgeIds(childId);
    final fresh = earned.difference(seen).toList();
    if (fresh.isNotEmpty) {
      unawaited(store.markBadgesSeen(childId, fresh));
      _ref.read(pendingBadgeToastProvider.notifier).state = [
        ..._ref.read(pendingBadgeToastProvider),
        ...fresh,
      ];
      for (final id in fresh) {
        // Badge ids are short fixed slugs, not free text — safe to record.
        _analytics.log(AnalyticsEvents.badgeUnlock, {'badge': id});
      }
    }

    // Hand the celebration everything worth showing, in one object. The
    // session counter drives the cool-down (docs/12 §12.6).
    final sessionIndex = _ref.read(sessionCompletionCountProvider);
    _ref.read(sessionCompletionCountProvider.notifier).state = sessionIndex + 1;
    _ref.read(pendingRewardProvider.notifier).state = RewardOutcome(
      xp: xp,
      coins: coins,
      stars: stars,
      levelUp: levelUp,
      badgeIds: fresh,
      streakSavedDays: store.takeShieldJustUsed() ? streak : 0,
      streak: streak,
      firstInSubject: firstInSubject,
      sessionIndex: sessionIndex,
    );

    _ref.read(economyTickProvider.notifier).state++;
    _ref.read(screenTimeTickProvider.notifier).state++;
    unawaited(_ref.read(syncEngineProvider).flush());
  }
}
