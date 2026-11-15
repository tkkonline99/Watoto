import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/classroom_sync_service.dart';
import '../../core/offline/offline_providers.dart';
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
  List<({String studentId, String nickname, int completedCount})> _remoteRoster =
      const [];
  final _joinCtrl = TextEditingController();

  static const _subjects = ['Math', 'Reading', 'Science', 'Animals', 'Coding'];

  @override
  void initState() {
    super.initState();
    final store = ref.read(offlineStoreProvider);
    _classCode = store.getCustomSetting(_codeKey) ?? 'WAT202';
    _focusSubject = store.getCustomSetting(_focusKey) ?? 'Math';
    _joinedCode = store.getCustomSetting(_joinedKey);
  }

  @override
  void dispose() {
    _joinCtrl.dispose();
    super.dispose();
  }

  Future<void> _joinClass() async {
    final code = _joinCtrl.text.trim().toUpperCase();
    if (code.length < 4) return;
    final store = ref.read(offlineStoreProvider);
    setState(() => _joinedCode = code);
    unawaited(store.setCustomSetting(_joinedKey, code));
    _joinCtrl.clear();
    final remoteFocus = await ClassroomSyncService(store).pullClassroomFocus(code);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          remoteFocus != null
              ? 'Joined class $code ($remoteFocus focus)!'
              : 'Joined class $code!',
        ),
      ),
    );
  }

  void _rotateCode() {
    final next = 'W${DateTime.now().millisecondsSinceEpoch % 90000 + 10000}';
    final store = ref.read(offlineStoreProvider);
    setState(() => _classCode = next);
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
    final store = ref.watch(offlineStoreProvider);
    final students = store.children;
    final libAsync = ref.watch(libraryProvider);

    return Scaffold(
      backgroundColor: WatotoColors.cloud,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/parent'),
        ),
        title: const Text(
          'Classroom Mode',
          style: TextStyle(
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
                'Class Code: $_classCode',
                style: const TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: const Text('Share with students to sync focus skills'),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    tooltip: 'Copy Code',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _classCode));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Class code copied!')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                  IconButton(
                    tooltip: 'New Code',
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
                  const Text(
                    'Assigned Focus Subject',
                    style: TextStyle(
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
                          label: Text(s),
                          selected: _focusSubject == s,
                          onSelected: (_) => _setFocus(s),
                        ),
                    ],
                  ),
                  if (_joinedCode != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Connected to Class: $_joinedCode',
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
                          decoration: const InputDecoration(
                            labelText: 'Join another Class Code',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: _joinClass,
                        child: const Text('Join'),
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
                        'Student Mastery (${students.length})',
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
                                      0, (sum, r) => sum + r.retries);
                                  lines.add(
                                    'S${i + 1},${s.ageBand.name},${recs.length},$avg,$retries',
                                  );
                                }
                                Clipboard.setData(
                                  ClipboardData(text: lines.join('\n')),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Anonymized pilot CSV copied (no child PII).',
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Pilot CSV'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final roster = await ClassroomSyncService(store)
                              .fetchClassroomRoster(_classCode);
                          if (!mounted) return;
                          setState(() => _remoteRoster = roster);
                        },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: const Text('Sync Roster'),
                      ),
                    ],
                  ),
                  StreamBuilder<
                      List<({String studentId, String nickname, int completedCount})>>(
                    stream: ClassroomSyncService(store).watchClassroomRoster(_classCode),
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
                                label: Text('${r.nickname} · ${r.completedCount} done'),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  if (students.isEmpty)
                    const Text('No student profiles added yet.')
                  else
                    libAsync.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (_, _) => const Text('Could not load library'),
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
                              subtitle: Text(
                                'Focus: $_focusSubject • ${computeSubjectMastery(items: repo.all.where((i) => i.subject == _focusSubject).toList(), records: store.reviewRecords(s.id)).firstOrNull?.masteredCount ?? 0} mastered',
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
