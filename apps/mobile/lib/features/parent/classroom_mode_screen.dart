import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/classroom_sync_service.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../gamification/skill_mastery.dart';
import '../library/library_repository.dart';

/// Teacher / Tutor Classroom Mode:
/// - Generates a persistent 6-character Class Code
/// - Assigns a focus subject playlist
/// - Displays a multi-student mastery table across all local child profiles
class ClassroomModeScreen extends ConsumerStatefulWidget {
  const ClassroomModeScreen({super.key});

  @override
  ConsumerState<ClassroomModeScreen> createState() =>
      _ClassroomModeScreenState();
}

class _ClassroomModeScreenState extends ConsumerState<ClassroomModeScreen> {
  static const _codeKey = 'classroom_code_v1';
  static const _focusKey = 'classroom_focus_v1';
  static const _joinedKey = 'classroom_joined_v1';

  late String _classCode;
  late String _focusSubject;
  String? _joinedCode;
  List<({String studentId, String nickname, int completedCount})>
  _remoteRoster = const [];
  late Stream<List<({String studentId, String nickname, int completedCount})>>
  _rosterStream;
  final _joinCtrl = TextEditingController();

  static const _subjects = ['Math', 'Reading', 'Science', 'Animals', 'Coding'];
  static const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String _randomClassCode() {
    final rng = math.Random.secure();
    final suffix = List.generate(
      5,
      (_) => _codeChars[rng.nextInt(_codeChars.length)],
    ).join();
    return 'W$suffix';
  }

  @override
  void initState() {
    super.initState();
    final store = ref.read(offlineStoreProvider);
    final existing = store.getCustomSetting(_codeKey);
    if (existing != null && existing.trim().length >= 4) {
      _classCode = existing.trim().toUpperCase();
    } else {
      _classCode = _randomClassCode();
      unawaited(store.setCustomSetting(_codeKey, _classCode));
    }
    _focusSubject = store.getCustomSetting(_focusKey) ?? 'Math';
    _joinedCode = store.getCustomSetting(_joinedKey);
    _rosterStream = ClassroomSyncService(
      store,
    ).watchClassroomRoster(_classCode);
  }

  @override
  void dispose() {
    _joinCtrl.dispose();
    super.dispose();
  }

  String _subjectLabel(String subject, String lang) {
    return switch ((subject, lang)) {
      ('Math', 'sw') => 'Hisabati',
      ('Math', 'fr') => 'Maths',
      ('Reading', 'sw') => 'Kusoma',
      ('Reading', 'fr') => 'Lecture',
      ('Science', 'sw') => 'Sayansi',
      ('Science', 'fr') => 'Sciences',
      ('Animals', 'sw') => 'Wanyama',
      ('Animals', 'fr') => 'Animaux',
      ('Coding', 'sw') => 'Mantiki',
      ('Coding', 'fr') => 'Code',
      _ => subject,
    };
  }

  Future<void> _joinClass() async {
    final code = _joinCtrl.text.trim().toUpperCase();
    if (code.length < 4) return;
    final lang = ref.read(localeProvider).languageCode;
    final store = ref.read(offlineStoreProvider);
    setState(() => _joinedCode = code);
    unawaited(store.setCustomSetting(_joinedKey, code));
    _joinCtrl.clear();
    final remoteFocus = await ClassroomSyncService(
      store,
    ).pullClassroomFocus(code);
    for (final child in store.children) {
      unawaited(
        ClassroomSyncService(store).pushRosterCheckIn(
          classCode: code,
          studentId: child.id,
          nickname: child.nickname,
          completedCount: store.reviewRecords(child.id).length,
        ),
      );
    }
    if (!mounted) return;
    if (remoteFocus != null) {
      setState(() => _focusSubject = remoteFocus);
    }
    final msg = switch (lang) {
      'sw' =>
        remoteFocus != null
            ? 'Umejiunga na darasa $code (somo: ${_subjectLabel(remoteFocus, lang)})!'
            : 'Umejiunga na darasa $code!',
      'fr' =>
        remoteFocus != null
            ? 'Classe $code rejointe (thème : ${_subjectLabel(remoteFocus, lang)}) !'
            : 'Classe $code rejointe !',
      _ =>
        remoteFocus != null
            ? 'Joined class $code ($remoteFocus focus)!'
            : 'Joined class $code!',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _rotateCode() {
    final next = _randomClassCode();
    final store = ref.read(offlineStoreProvider);
    setState(() {
      _classCode = next;
      _remoteRoster = const [];
      _rosterStream = ClassroomSyncService(store).watchClassroomRoster(next);
    });
    unawaited(store.setCustomSetting(_codeKey, next));
    unawaited(
      ClassroomSyncService(store).pushClassroomFocus(
        classCode: next,
        focusSubject: _focusSubject,
      ),
    );
  }

  void _setFocus(String subject) {
    final store = ref.read(offlineStoreProvider);
    setState(() => _focusSubject = subject);
    unawaited(store.setCustomSetting(_focusKey, subject));
    unawaited(
      ClassroomSyncService(store).pushClassroomFocus(
        classCode: _classCode,
        focusSubject: subject,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final store = ref.watch(offlineStoreProvider);
    final students = store.children;
    final libAsync = ref.watch(libraryProvider);

    final screenTitle = switch (lang) {
      'sw' => 'Hali ya Darasani',
      'fr' => 'Mode Classe',
      _ => 'Classroom Mode',
    };
    final codeTitle = switch (lang) {
      'sw' => 'Msimbo wa Darasa: $_classCode',
      'fr' => 'Code de classe : $_classCode',
      _ => 'Class Code: $_classCode',
    };
    final codeSubtitle = switch (lang) {
      'sw' => 'Shiriki na wanafunzi kusawazisha somo kuu',
      'fr' => 'Partagez avec les élèves pour synchroniser la matière',
      _ => 'Share with students to sync focus skills',
    };
    final copyTooltip = switch (lang) {
      'sw' => 'Nakili Msimbo',
      'fr' => 'Copier le code',
      _ => 'Copy Code',
    };
    final copiedMsg = switch (lang) {
      'sw' => 'Msimbo wa darasa umenakiliwa!',
      'fr' => 'Code de classe copié !',
      _ => 'Class code copied!',
    };
    final rotateTooltip = switch (lang) {
      'sw' => 'Msimbo Mpya',
      'fr' => 'Nouveau code',
      _ => 'New Code',
    };
    final focusHeading = switch (lang) {
      'sw' => 'Somo Kuu Lililochaguliwa',
      'fr' => 'Matière prioritaire assignée',
      _ => 'Assigned Focus Subject',
    };
    final joinLabel = switch (lang) {
      'sw' => 'Jiunge na Msimbo wa Darasa jingine',
      'fr' => 'Rejoindre un autre code de classe',
      _ => 'Join another Class Code',
    };
    final joinButtonLabel = switch (lang) {
      'sw' => 'Jiunge',
      'fr' => 'Rejoindre',
      _ => 'Join',
    };
    final masteryHeading = switch (lang) {
      'sw' => 'Umahiri wa Wanafunzi (${students.length})',
      'fr' => 'Maîtrise des élèves (${students.length})',
      _ => 'Student Mastery (${students.length})',
    };
    final csvCopiedMsg = switch (lang) {
      'sw' => 'CSV isiyo na taarifa binafsi za mtoto imenakiliwa.',
      'fr' => 'CSV anonymisé copié (aucune donnée personnelle d’enfant).',
      _ => 'Anonymized pilot CSV copied (no child PII).',
    };
    final csvBtnLabel = switch (lang) {
      'sw' => 'CSV ya Majaribio',
      'fr' => 'CSV pilote',
      _ => 'Pilot CSV',
    };
    final syncBtnLabel = switch (lang) {
      'sw' => 'Sawazisha Orodha',
      'fr' => 'Synchroniser',
      _ => 'Sync Roster',
    };
    final emptyStudentsLabel = switch (lang) {
      'sw' => 'Bado hakuna wasifu wa mwanafunzi ulioongezwa.',
      'fr' => 'Aucun profil d’élève ajouté pour le moment.',
      _ => 'No student profiles added yet.',
    };
    final loadErrorLabel = switch (lang) {
      'sw' => 'Imeshindwa kupakia maktaba',
      'fr' => 'Impossible de charger la bibliothèque',
      _ => 'Could not load library',
    };

    return Scaffold(
      backgroundColor: WatotoColors.cloud,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/parent'),
        ),
        title: Text(
          screenTitle,
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.qr_code_2_rounded, size: 36),
              title: Text(
                codeTitle,
                style: const TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(codeSubtitle),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    tooltip: copyTooltip,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _classCode));
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(copiedMsg)));
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                  IconButton(
                    tooltip: rotateTooltip,
                    onPressed: _rotateCode,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    focusHeading,
                    style: const TextStyle(
                      fontFamily: 'Baloo2',
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _subjects)
                        ChoiceChip(
                          label: Text(_subjectLabel(s, lang)),
                          selected: _focusSubject == s,
                          onSelected: (_) => _setFocus(s),
                        ),
                    ],
                  ),
                  if (_joinedCode != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      switch (lang) {
                        'sw' => 'Imeunganishwa na Darasa: $_joinedCode',
                        'fr' => 'Connecté à la classe : $_joinedCode',
                        _ => 'Connected to Class: $_joinedCode',
                      },
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: WatotoColors.leaf,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _joinCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: joinLabel,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: _joinClass,
                        child: Text(joinButtonLabel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        masteryHeading,
                        style: const TextStyle(
                          fontFamily: 'Baloo2',
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: students.isEmpty
                            ? null
                            : () {
                                final lines = <String>[
                                  'student_index,age_band,items_attempted,avg_score_pct,total_retries',
                                ];
                                for (var i = 0; i < students.length; i++) {
                                  final s = students[i];
                                  final recs = store.reviewRecords(s.id);
                                  final avg = recs.isEmpty
                                      ? 0
                                      : (recs
                                                    .map((r) => r.lastScore)
                                                    .reduce((a, b) => a + b) /
                                                recs.length)
                                            .round();
                                  final retries = recs.fold<int>(
                                    0,
                                    (sum, r) => sum + r.retries,
                                  );
                                  lines.add(
                                    'S${i + 1},${s.ageBand.name},${recs.length},$avg,$retries',
                                  );
                                }
                                Clipboard.setData(
                                  ClipboardData(text: lines.join('\n')),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(csvCopiedMsg)),
                                );
                              },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text(csvBtnLabel),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final roster = await ClassroomSyncService(
                            store,
                          ).fetchClassroomRoster(_classCode);
                          if (!mounted) return;
                          setState(() => _remoteRoster = roster);
                        },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: Text(syncBtnLabel),
                      ),
                    ],
                  ),
                  StreamBuilder<
                    List<({String studentId, String nickname, int completedCount})>
                  >(
                    stream: _rosterStream,
                    initialData: _remoteRoster,
                    builder: (context, snapshot) {
                      final roster = snapshot.data ?? _remoteRoster;
                      if (roster.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final r in roster)
                              Chip(
                                label: Text(
                                  switch (lang) {
                                    'sw' =>
                                      '${r.nickname} · ${r.completedCount} zimekamilika',
                                    'fr' =>
                                      '${r.nickname} · ${r.completedCount} terminés',
                                    _ =>
                                      '${r.nickname} · ${r.completedCount} done',
                                  },
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  if (students.isEmpty)
                    Text(emptyStudentsLabel)
                  else
                    libAsync.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (_, _) => Text(loadErrorLabel),
                      data: (repo) => Column(
                        children: [
                          for (final s in students)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Text(
                                s.emoji,
                                style: const TextStyle(fontSize: 28),
                              ),
                              title: Text(s.nickname),
                              subtitle: Builder(
                                builder: (_) {
                                  final mastered =
                                      computeSubjectMastery(
                                        items: repo.all
                                            .where(
                                              (i) => i.subject == _focusSubject,
                                            )
                                            .toList(),
                                        records: store.reviewRecords(s.id),
                                      ).firstOrNull?.masteredCount ??
                                      0;
                                  final subj = _subjectLabel(
                                    _focusSubject,
                                    lang,
                                  );
                                  return Text(switch (lang) {
                                    'sw' => 'Somo: $subj • $mastered amemudu',
                                    'fr' => 'Matière : $subj • $mastered maîtrisés',
                                    _ => 'Focus: $_focusSubject • $mastered mastered',
                                  });
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
