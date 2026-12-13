import 'dart:async';

import 'dart:convert';

import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ai/watoto_ai_engine.dart';
import '../../core/analytics/analytics.dart';
import '../../core/audio/narration.dart';
import '../../core/audio/voice_pack_service.dart';
import '../../core/l10n/store_error_text.dart';
import '../../core/offline/desktop_export_stub.dart'
    if (dart.library.io) '../../core/offline/desktop_export_io.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/accessibility_settings.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../data/cloud/cloud_sync.dart';
import '../../domain/models/child_profile.dart';
import '../../features/auth/entitlements.dart';
import '../../features/auth/parent_gate_dialog.dart';
import '../../features/gamification/achievements_sheet.dart';
import '../../features/gamification/badge_stats_source.dart';
import '../../features/gamification/micro_skill_diagnostics.dart';
import '../../features/gamification/skill_mastery.dart';
import '../../features/library/library_repository.dart';
import '../../l10n/gen/app_localizations.dart';
import 'family_layer.dart';
import 'parent_analytics_card.dart';
import 'parent_insights.dart';
import 'pdf_download_io.dart'
    if (dart.library.js_interop) 'pdf_download_web.dart';
import 'printable_worksheet.dart';
import 'reminders/reminder_service.dart';
import 'weekly_snapshot.dart';

/// A goal the whole household shares this week.
///
/// Shared rather than competitive on purpose (docs/12 §12.5): siblings pulling
/// toward one number cannot produce a loser, which a leaderboard always does.
class _FamilyChallengeCard extends ConsumerWidget {
  const _FamilyChallengeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    ref.watch(economyTickProvider);
    final store = ref.watch(offlineStoreProvider);
    final challenge = familyChallengeFor(store);
    if (store.children.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  challenge.complete ? '🏆' : '🎯',
                  style: const TextStyle(fontSize: 24),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.familyChallenge,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  '${challenge.done}/${challenge.goal}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: challenge.progress,
                minHeight: 10,
                backgroundColor: WatotoColors.sun.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation(
                  challenge.complete ? WatotoColors.leaf : WatotoColors.mango,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              challenge.complete
                  ? l10n.familyChallengeDone
                  : l10n.familyChallengeBody(challenge.remaining),
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets a grown-up leave a message the child meets next time they open the
/// app. A fixed set of phrases — never free text — keeps this safe by
/// construction and takes one tap.
class _SendCheerRow extends ConsumerWidget {
  const _SendCheerRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final child = ref.watch(activeChildProvider);
    if (child == null) return const SizedBox.shrink();
    final store = ref.watch(offlineStoreProvider);

    Future<void> send(CheerKind kind) async {
      await store.sendCheer(
        child.id,
        encodeCheer(kind, DateTime.now()),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.cheerSent(child.nickname))),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.sendCheer(child.nickname),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.sendCheerBody,
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kind in allCheers)
              ActionChip(
                avatar: Text(cheerEmoji(kind)),
                label: Text(
                  switch (kind) {
                    CheerKind.proud => l10n.cheerProud,
                    CheerKind.wow => l10n.cheerWow,
                    CheerKind.keepGoing => l10n.cheerKeepGoing,
                    CheerKind.loveIt => l10n.cheerLoveIt,
                  },
                ),
                onPressed: () => send(kind),
              ),
          ],
        ),
      ],
    );
  }
}

/// Practice reminders — parent-facing and opt-in (docs/12 §12.6). Nothing is
/// ever pushed to a child, and nothing is scheduled until this is switched on.
class _RemindersSection extends ConsumerStatefulWidget {
  const _RemindersSection();

  @override
  ConsumerState<_RemindersSection> createState() => _RemindersSectionState();
}

class _RemindersSectionState extends ConsumerState<_RemindersSection> {
  bool? _supported;
  String? _note;

  @override
  void initState() {
    super.initState();
    // Probe once: web and desktop-without-a-notifier say no, and the row
    // explains itself rather than offering a switch that cannot work.
    ref
        .read(reminderServiceProvider)
        .isSupported()
        .then((value) {
      if (mounted) setState(() => _supported = value);
    });
  }

  Future<void> _toggle(bool on) async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(reminderServiceProvider);
    final achieved = await service.setEnabled(on, l10n: l10n);
    if (!mounted) return;
    setState(() {
      // Asking for `on` and getting `false` back means the OS refused.
      _note = (on && !achieved) ? l10n.remindersDenied : null;
    });
    ref.read(reminderTickProvider.notifier).state++;
  }

  Future<void> _pickTime() async {
    final l10n = AppLocalizations.of(context);
    final store = ref.read(offlineStoreProvider);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: store.reminderHour,
        minute: store.reminderMinute,
      ),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(reminderServiceProvider)
        .setTime(picked.hour, picked.minute, l10n: l10n);
    if (!mounted) return;
    ref.read(reminderTickProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.watch(reminderTickProvider);
    final store = ref.watch(offlineStoreProvider);
    final enabled = store.remindersEnabled;
    final supported = _supported;

    if (supported == false) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.notifications_off_outlined),
        title: Text(l10n.remindersTitle),
        subtitle: Text(l10n.remindersUnsupported),
      );
    }

    final time = TimeOfDay(
      hour: store.reminderHour,
      minute: store.reminderMinute,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: enabled,
          title: Text(l10n.remindersTitle),
          subtitle: Text(l10n.remindersBody),
          // Null while the platform probe is in flight.
          onChanged: supported == null ? null : _toggle,
        ),
        if (enabled)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule_outlined),
            title: Text(l10n.reminderTimeLabel),
            subtitle: Text(time.format(context)),
            onTap: _pickTime,
          ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _note!,
              style: const TextStyle(fontSize: 12, color: Colors.redAccent),
            ),
          ),
      ],
    );
  }
}

Future<void> _editNickname(
  BuildContext context,
  WidgetRef ref,
  ChildProfile child,
) async {
  final l10n = AppLocalizations.of(context);
  final store = ref.read(offlineStoreProvider);
  if (!store.canEditChildNickname(child.id)) {
    final days =
        nicknameCooldownDaysRemaining(child.nicknameChangedAt);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.nicknameCooldown(days))),
      );
    }
    return;
  }
  final controller = TextEditingController(text: child.nickname);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.editNicknameTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.editNicknameBody),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: l10n.childNickname,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l10n.save),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) {
    controller.dispose();
    return;
  }
  try {
    await store.updateChildNickname(
      childId: child.id,
      nickname: controller.text,
    );
    // The name itself is child PII and never leaves the device — only the
    // fact that a rename happened is recorded.
    ref.read(analyticsProvider).log(AnalyticsEvents.nicknameChange);
    ref.read(sessionProvider.notifier).touchProfiles();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.nicknameUpdated)),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            storeErrorText(l10n, e, fallback: l10n.nicknameUpdateFailed),
          ),
        ),
      );
    }
  } finally {
    controller.dispose();
  }
}

String _insightHeadline(AppLocalizations l10n, ParentInsight insight) =>
    switch (insight.kind) {
      InsightKind.quietWeek => l10n.insightQuietWeek,
      InsightKind.strongWeek => l10n.insightStrongWeek,
      InsightKind.streak => l10n.insightStreak(insight.days),
      InsightKind.stars => l10n.insightStars,
      InsightKind.oneDay => l10n.insightOneDay,
    };

String _insightDetail(
  AppLocalizations l10n,
  ParentInsight insight,
  String nickname,
) =>
    switch (insight.kind) {
      InsightKind.quietWeek => l10n.insightQuietWeekDetail(nickname),
      InsightKind.strongWeek =>
        l10n.insightStrongWeekDetail(nickname, insight.count),
      InsightKind.streak => l10n.insightStreakDetail,
      InsightKind.stars => l10n.insightStarsDetail(insight.count),
      InsightKind.oneDay => l10n.insightOneDayDetail,
    };

/// Tells a parent why the app went quiet.
///
/// Swahili in particular ships on very few devices, so an audio-first family
/// could open the app and simply get silence with no explanation. Shows only
/// once the engine has actually been probed and come back empty.
class _NarrationAvailabilityNotice extends ConsumerWidget {
  const _NarrationAvailabilityNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final lang = ref.watch(localeProvider).languageCode;
    final narration = ref.watch(narrationProvider.notifier);
    if (!ref.watch(narrationProvider) || !narration.isKnownUnavailable(lang)) {
      return const SizedBox.shrink();
    }
    final languageName = switch (lang) {
      'sw' => 'Kiswahili',
      'fr' => 'Français',
      _ => 'English',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Semantics(
        container: true,
        label: '${l10n.narrationUnavailableTitle}. '
            '${l10n.narrationUnavailableBody(languageName)}',
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: WatotoColors.sun.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.volume_off_outlined, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.narrationUnavailableTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(l10n.narrationUnavailableBody(languageName)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Restore a previously exported backup.
///
/// This build keeps everything on device, so a reinstall or a lost phone used
/// to mean a child started from zero — the export existed but nothing could
/// read it back. Paste-based rather than file-picker-based so it works
/// identically on web, mobile and desktop without another plugin.
Future<void> _restoreBackupFlow(
  BuildContext context,
  WidgetRef ref,
  OfflineStore store,
) async {
  final l10n = AppLocalizations.of(context);
  if (!await showParentGateDialog(context, ref)) return;
  if (!context.mounted) return;

  final controller = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.restoreBackup),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.restoreBackupPaste),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            maxLines: 5,
            minLines: 3,
            autofocus: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l10n.restoreBackupAction),
        ),
      ],
    ),
  );

  final raw = controller.text;
  controller.dispose();
  if (confirmed != true || raw.trim().isEmpty) return;

  String message;
  var restored = false;
  try {
    final result = await restoreFamilyBackup(store, raw);
    restored = !result.isEmpty;
    message = result.isEmpty
        ? l10n.restoreBackupNothing
        : l10n.restoreBackupDone(
            result.childrenRestored,
            result.progressRestored,
          );
  } on FormatException {
    message = l10n.restoreBackupInvalid;
  }

  ref.read(analyticsProvider).log(AnalyticsEvents.backupRestore, {
    'restored': restored,
  });
  if (restored) {
    // Profiles and balances changed underneath the UI.
    ref.read(sessionProvider.notifier).touchProfiles();
    ref.read(economyTickProvider.notifier).state++;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _SyncStatusCard extends ConsumerStatefulWidget {
  const _SyncStatusCard({required this.l10n});
  final AppLocalizations l10n;

  @override
  ConsumerState<_SyncStatusCard> createState() => _SyncStatusCardState();
}

class _SyncStatusCardState extends ConsumerState<_SyncStatusCard> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final engine = ref.read(syncEngineProvider);
      engine.resetBackoff();
      await engine.flush();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final engine = ref.watch(syncEngineProvider);
    final pending = engine.pendingCount;
    final err = engine.lastError;
    final message = err != null
        ? l10n.syncStatusError
        : pending > 0
            ? l10n.syncStatusPending(pending)
            : l10n.syncStatusOk;
    return Card(
      child: ListTile(
        leading: Icon(
          err != null
              ? Icons.cloud_off_rounded
              : pending > 0
                  ? Icons.cloud_upload_rounded
                  : Icons.cloud_done_rounded,
          color: WatotoColors.sky,
        ),
        title: Text(message),
        trailing: (pending > 0 || err != null)
            ? IconButton(
                key: const ValueKey('sync-now-button'),
                icon: _syncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded),
                onPressed: _syncing ? null : _syncNow,
              )
            : null,
      ),
    );
  }
}

/// Parent dashboard: per-child progress, consent management, add child.
/// Reached only through the PIN gate (router guard).
class ParentDashboardScreen extends ConsumerWidget {
  const ParentDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    ref.watch(sessionProvider); // rebuild after consent / profile changes
    final store = ref.watch(offlineStoreProvider);
    final children = ref.watch(childrenProvider);
    final consent = store.consent;
    final textScale = ref.watch(textScaleProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.parentZone),
        actions: [
          IconButton(
            tooltip: l10n.lockParentZone,
            icon: const Icon(Icons.logout),
            onPressed: () {
              ref.read(sessionProvider.notifier).lockParent();
              context.go('/');
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l10n.weeklySnapshot, style: _section),
            const SizedBox(height: 8),
            for (final child in children)
              _WeeklyCard(
                nickname: child.nickname,
                emoji: child.emoji,
                snap: weeklySnapshotFor(store, child.id),
                l10n: l10n,
              ),
            if (children.isEmpty)
              Text(
                l10n.weeklySnapshotEmpty,
                style: const TextStyle(color: Colors.black54),
              ),
            if (children.isNotEmpty)
              ref.watch(libraryProvider).maybeWhen(
                    data: (repo) {
                      final active =
                          ref.watch(activeChildProvider) ?? children.first;
                      final mastery = computeSubjectMastery(
                        items: repo.all,
                        records: store.reviewRecords(active.id),
                      );
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SkillMasteryCard(subjects: mastery),
                      );
                    },
                    orElse: () => const SizedBox.shrink(),
                  ),
            const SizedBox(height: 12),
            _LearningComfortCard(),
            if (children.isNotEmpty) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final active =
                      ref.watch(activeChildProvider) ?? children.first;
                  final lang = Localizations.localeOf(context).languageCode;
                  String tr(String en, String sw, String fr) => switch (lang) {
                    'sw' => sw,
                    'fr' => fr,
                    _ => en,
                  };
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ParentAnalyticsCard(
                        childName: active.nickname,
                        attempts: store.attemptHistory(active.id),
                        records: store.reviewRecords(active.id),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () {
                          final due = store
                              .reviewRecords(active.id)
                              .where((r) => r.reps < 3)
                              .take(5)
                              .toList();
                          final worksheetLines = [
                            if (due.isEmpty)
                              tr(
                                '10-minute story read-along + 5 addition facts (1-10)',
                                'Dakika 10 kusoma hadithi pamoja + maswali 5 ya kujumlisha (1-10)',
                                '10 min de lecture partagée + 5 additions (1-10)',
                              )
                            else
                              for (final r in due)
                                '${r.subject} (Stage ${r.stage}): ${r.itemId}',
                          ];
                          final pdfBytes = buildPracticePdfBytes(
                            title: 'Watoto Practice Sheet - ${active.nickname}',
                            lines: worksheetLines,
                          );
                          final lines = [
                            '${tr('Watoto Practice Sheet', 'Karatasi ya Mazoezi ya Watoto', 'Fiche d’exercices Watoto')} — ${active.nickname}',
                            for (final l in worksheetLines) '• $l',
                            '',
                            'PDF (${pdfBytes.length} bytes)',
                          ].join('\n');
                          Clipboard.setData(ClipboardData(text: lines));
                          showDialog<void>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: Text(
                                tr(
                                  'Printable Practice Sheet',
                                  'Karatasi ya Mazoezi ya Kuchapisha',
                                  'Fiche d’exercices imprimable',
                                ),
                              ),
                              content: SelectableText(lines),
                              actions: [
                                FilledButton.tonalIcon(
                                  onPressed: () async {
                                    final certBytes =
                                        buildAchievementCertificatePdfBytes(
                                          childName: active.nickname,
                                          xp: store.xpFor(active.id),
                                          streakDays: store.streakFor(
                                            active.id,
                                          ),
                                          masteredLabels: {
                                            for (final r in store.reviewRecords(
                                              active.id,
                                            ))
                                              if (r.reps >= 2) r.subject,
                                          }.toList(),
                                        );
                                    final saved = await saveOrDownloadPdf(
                                      bytes: certBytes,
                                      filename:
                                          'watoto_certificate_${active.nickname.toLowerCase()}.pdf',
                                    );
                                    if (!context.mounted) return;
                                    Navigator.pop(context);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${tr('Certificate saved', 'Cheti kimehifadhiwa', 'Certificat enregistré')}: $saved',
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.workspace_premium_rounded,
                                  ),
                                  label: Text(
                                    tr(
                                      'Certificate PDF',
                                      'Cheti PDF',
                                      'Certificat PDF',
                                    ),
                                  ),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () async {
                                    final saved = await saveOrDownloadPdf(
                                      bytes: pdfBytes,
                                      filename:
                                          'watoto_practice_${active.nickname.toLowerCase()}.pdf',
                                    );
                                    if (!context.mounted) return;
                                    Navigator.pop(context);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${tr('PDF saved', 'PDF imehifadhiwa', 'PDF enregistré')}: $saved',
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.download_rounded),
                                  label: Text(
                                    tr(
                                      'Download PDF',
                                      'Pakua PDF',
                                      'Télécharger le PDF',
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: Text(l10n.done),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: const Icon(Icons.print_rounded),
                        label: Text(
                          tr(
                            'Generate Printable Practice Sheet',
                            'Tengeneza Karatasi ya Mazoezi ya Kuchapisha',
                            'Générer une fiche d’exercices imprimable',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/classroom'),
                        icon: const Icon(Icons.school_rounded),
                        label: Text(
                          tr(
                            'Teacher / Classroom Mode',
                            'Hali ya Mwalimu / Darasani',
                            'Mode Enseignant / Classe',
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 16),
            Text(l10n.parentInsights, style: _section),
            const SizedBox(height: 8),
            for (final child in children)
              for (final insight in buildParentInsights(
                store: store,
                childId: child.id,
                nickname: child.nickname,
              ))
                Card(
                  child: ListTile(
                    leading: Text(
                      insight.tone == 'cheer'
                          ? '🌟'
                          : insight.tone == 'nudge'
                              ? '💡'
                              : '📋',
                      style: const TextStyle(fontSize: 22),
                    ),
                    title: Text(
                      '${child.nickname}: ${_insightHeadline(l10n, insight)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _insightDetail(l10n, insight, child.nickname),
                    ),
                  ),
                ),
            if (children.isEmpty)
              Text(
                l10n.parentInsightsEmpty,
                style: const TextStyle(color: Colors.black54),
              ),
            const SizedBox(height: 16),
            _SyncStatusCard(l10n: l10n),
            const Divider(height: 32),
            Text(l10n.children, style: _section),
            const SizedBox(height: 8),
            for (final child in children)
              Builder(
                builder: (context) {
                  final xp = store.xpFor(child.id);
                  final stats = badgeStatsFor(store, child.id);
                  final badges = heldBadgesFor(store, child.id);
                  final stars = store.totalStars(child.id);
                  final coins = store.coinsFor(child.id);
                  return Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: WatotoColors.sun,
                            child: Text(
                              child.emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                          title: Text(
                            child.nickname,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${l10n.ageBandLabel(child.ageBand.label)} · '
                            '${l10n.levelLabel(stats.level)}',
                          ),
                          onLongPress: () => _editNickname(context, ref, child),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: l10n.editNicknameTitle,
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                onPressed: () =>
                                    _editNickname(context, ref, child),
                              ),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '$xp XP · ${'⭐' * (stars.clamp(0, 3) == 0 ? 0 : 1)}$stars',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: WatotoColors.mango,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    '${l10n.lessonsDone(store.completedLessonCount(child.id))} · 🪙 $coins',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: badges.isEmpty
                                ? Text(
                                    l10n.noBadgesYet,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.black54,
                                    ),
                                  )
                                : Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      for (final b in badges)
                                        Tooltip(
                                          message: badgeLabel(l10n, b.id),
                                          child: Text(
                                            b.emoji,
                                            style: const TextStyle(
                                              fontSize: 22,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l10n.addChild),
              onPressed: () => context.go('/profiles/add'),
            ),
            if (children.isNotEmpty) ...[
              const SizedBox(height: 16),
              _AiParentCoachCard(
                child: ref.watch(activeChildProvider) ?? children.first,
              ),
            ],
            const Divider(height: 32),
            Text(l10n.screenTime, style: _section),
            const SizedBox(height: 8),
            Text(
              l10n.screenTimeBody,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final mins in const [0, 15, 25, 45])
                  ChoiceChip(
                    label: Text(
                      mins == 0
                          ? l10n.screenTimeOff
                          : l10n.screenTimeMinutes(mins),
                    ),
                    selected: store.screenTimeLimitMinutes() == mins,
                    onSelected: (_) async {
                      await store.setScreenTimeLimitMinutes(mins);
                      ref.read(screenTimeTickProvider.notifier).state++;
                    },
                  ),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_outlined),
              title: Text(l10n.screenTimeUsed(
                store.screenTimeUsedSeconds() ~/ 60,
              )),
              trailing: TextButton(
                onPressed: () async {
                  await store.grantScreenTimeGrace(minutes: 10);
                  ref.read(screenTimeTickProvider.notifier).state++;
                },
                child: Text(l10n.restGrace),
              ),
            ),
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                ref.watch(isPremiumProvider)
                    ? Icons.workspace_premium
                    : Icons.workspace_premium_outlined,
                color: WatotoColors.mango,
              ),
              title: Text(l10n.premiumTitle),
              subtitle: Text(
                freePremiumMapSummary(
                  l10n,
                  isPremium: ref.watch(isPremiumProvider),
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/paywall'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.military_tech_outlined),
              title: Text(l10n.certificateTitle),
              subtitle: Text(l10n.certificateSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                if (ref.read(activeChildProvider) == null &&
                    children.isNotEmpty) {
                  await ref
                      .read(sessionProvider.notifier)
                      .selectChild(children.first.id);
                }
                if (context.mounted) unawaited(context.push('/certificate'));
              },
            ),
            const Divider(height: 32),
            // The curriculum browser — every age's topics, theme and grown-up
            // tip — was routed but linked from nowhere.
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.map_outlined),
              title: Text(l10n.curriculum),
              subtitle: Text(l10n.curriculumOverviewBody),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/curriculum'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(l10n.curriculumGuides),
              subtitle: Text(l10n.curriculumGuidesBody),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/parent/guides'),
            ),
            const Divider(height: 32),
            Text(l10n.privacyData, style: _section),
            const SizedBox(height: 8),
            SwitchListTile(
              value: consent.aiFeatures,
              title: Text(l10n.consentAi),
              subtitle: Text(l10n.consentAiBody),
              onChanged: (v) => ref
                  .read(sessionProvider.notifier)
                  .saveConsent(consent.copyWith(aiFeatures: v)),
            ),
            SwitchListTile(
              value: consent.voiceRecording,
              title: Text(l10n.consentVoice),
              subtitle: Text(l10n.consentVoiceBody),
              onChanged: (v) => ref
                  .read(sessionProvider.notifier)
                  .saveConsent(consent.copyWith(voiceRecording: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ref.watch(analyticsOptInProvider),
              title: Text(l10n.analyticsOptIn),
              subtitle: Text(l10n.analyticsOptInBody),
              onChanged: (v) =>
                  ref.read(analyticsOptInProvider.notifier).set(v),
            ),
            const Divider(height: 32),
            Text(l10n.accessibility, style: _section),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.format_size, color: WatotoColors.deep),
                const SizedBox(width: 12),
                Text(
                  l10n.textSize,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _sizeChip(ref, l10n.textSizeSmall, 1.0, textScale),
                _sizeChip(ref, l10n.textSizeMedium, 1.3, textScale),
                _sizeChip(ref, l10n.textSizeLarge, 1.6, textScale),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ref.watch(narrationProvider),
              title: Text(l10n.readAloud),
              subtitle: Text(l10n.readAloudBody),
              onChanged: (_) => ref.read(narrationProvider.notifier).toggle(),
            ),
            StatefulBuilder(
              builder: (context, setLocal) {
                final lang = ref.watch(localeProvider).languageCode;
                final chimeTitle = switch (lang) {
                  'sw' => 'Kengele Tulivu ya Hadithi',
                  'fr' => 'Carillon Doux des Histoires',
                  _ => 'Story Ambient Chime',
                };
                final chimeBody = switch (lang) {
                  'sw' => 'Cheza sauti laini wakati wa kufungua kitabu cha hadithi.',
                  'fr' => 'Joue un doux carillon à l’ouverture d’une histoire.',
                  _ => 'Play a gentle warm chime when opening a story.',
                };
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: store.getCustomSetting('story_ambient_v1') != '0',
                  title: Text(chimeTitle),
                  subtitle: Text(chimeBody),
                  onChanged: (v) async {
                    await store.setCustomSetting('story_ambient_v1', v ? '1' : '0');
                    setLocal(() {});
                  },
                );
              },
            ),
            const _NarrationAvailabilityNotice(),
            const _VoicePreviewCard(),
            const _VoicePackCard(),
            const _OfflineCurriculumPackCard(),
            const _MicroSkillDiagnosticsCard(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ref.watch(dyslexiaFriendlyProvider) ||
                  ref.watch(accessibilitySettingsProvider).dyslexiaFont,
              title: Text(l10n.readingEase),
              subtitle: Text(l10n.readingEaseBody),
              onChanged: (v) {
                ref.read(dyslexiaFriendlyProvider.notifier).set(v);
                ref
                    .read(accessibilitySettingsProvider.notifier)
                    .toggleDyslexiaFont(v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ref.watch(highContrastProvider),
              title: Text(l10n.highContrast),
              subtitle: Text(l10n.highContrastBody),
              onChanged: (v) =>
                  ref.read(highContrastProvider.notifier).set(v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ref.watch(reducedMotionProvider) ||
                  ref.watch(accessibilitySettingsProvider).calmMode,
              title: Text(l10n.reducedMotion),
              subtitle: Text(l10n.reducedMotionBody),
              onChanged: (v) {
                ref.read(reducedMotionProvider.notifier).set(v);
                ref
                    .read(accessibilitySettingsProvider.notifier)
                    .toggleCalmMode(v);
              },
            ),
            const Divider(height: 32),
            const _FamilyChallengeCard(),
            const SizedBox(height: 12),
            const _SendCheerRow(),
            const Divider(height: 32),
            const _RemindersSection(),
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.download_outlined),
              title: Text(l10n.exportData),
              subtitle: Text(l10n.exportDataBody),
              onTap: () async {
                if (!await showParentGateDialog(context, ref)) return;
                if (!context.mounted) return;
                // Portable backup (reinstall handoff) + human-readable export.
                final backup = buildFamilyBackup(store);
                final json = const JsonEncoder.withIndent('  ')
                    .convert(store.exportFamilyData());
                final bundle = '${backup.toJsonString()}\n---\n$json';
                await Clipboard.setData(ClipboardData(text: bundle));
                // On Windows/macOS/Linux also write a file parents can open.
                final path = await writeFamilyExportFile(bundle);
                ref.read(analyticsProvider).log(AnalyticsEvents.exportData);
                ref.read(analyticsProvider).log(AnalyticsEvents.backupExport, {
                  'children': children.length,
                  'toFile': path != null,
                });
                if (!context.mounted) return;
                final msg = path == null
                    ? l10n.exportDataCopied
                    : '${l10n.exportDataCopied}\n$path';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(msg)),
                );
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.upload_outlined),
              title: Text(l10n.restoreBackup),
              subtitle: Text(l10n.restoreBackupBody),
              onTap: () => _restoreBackupFlow(context, ref, store),
            ),
            for (final child in children)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: Text(l10n.deleteChild(child.nickname)),
                subtitle: Text(l10n.deleteChildBody),
                onTap: () async {
                  if (!await showParentGateDialog(context, ref)) return;
                  if (!context.mounted) return;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(l10n.deleteChild(child.nickname)),
                      content: Text(l10n.deleteChildConfirm),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(l10n.cancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(l10n.delete),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await store.deleteChild(child.id);
                  ref.read(sessionProvider.notifier).touchProfiles();
                  if (ref.read(sessionProvider).activeChildId == child.id) {
                    ref.read(sessionProvider.notifier).switchChild();
                  }
                },
              ),
            const Divider(height: 32),
            Text(l10n.legalSection, style: _section),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(l10n.privacyPolicy),
              subtitle: Text(l10n.legalDraftNote),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/parent/legal/privacy'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(l10n.termsOfService),
              subtitle: Text(l10n.legalDraftNote),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/parent/legal/terms'),
            ),
            const Divider(height: 32),
            ListTile(
              leading: const Icon(Icons.switch_account),
              title: Text(l10n.switchChild),
              onTap: () {
                ref.read(sessionProvider.notifier).lockParent();
                ref.read(sessionProvider.notifier).switchChild();
                context.go('/profiles');
              },
            ),
          ],
        ),
      ),
    );
  }

  static const _section = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w800,
    color: WatotoColors.deep,
  );
}

/// A selectable text-size chip; [value] is the multiplier it applies.
Widget _sizeChip(WidgetRef ref, String label, double value, double current) {
  return ChoiceChip(
    label: Text(label),
    selected: (current - value).abs() < 0.01,
    onSelected: (_) => ref.read(textScaleProvider.notifier).set(value),
  );
}

class _AiParentCoachCard extends ConsumerWidget {
  const _AiParentCoachCard({required this.child});
  final ChildProfile child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final store = ref.watch(offlineStoreProvider);
    final consent = store.consent;
    final briefing = ref.watch(watotoAiEngineProvider).generateParentCoachBriefing(
          childId: child.id,
          nickname: child.nickname,
          locale: locale,
        );

    final heading = switch (locale) {
      'sw' => '🧑‍🏫📊 Kocha wa AI kwa Mzazi (${child.nickname})',
      'fr' => '🧑‍🏫📊 Coach Parent IA (${child.nickname})',
      _ => '🧑‍🏫📊 AI Parent Coach (${child.nickname})',
    };

    final subheading = switch (locale) {
      'sw' => 'Michezo ya Dakika 3 Bila Skrini (Nyumbani):',
      'fr' => 'Activités de 3 Minutes Sans Écran (Maison) :',
      _ => '3-Minute Screen-Free Family Games:',
    };

    return Card(
      key: const ValueKey('ai-parent-coach-card'),
      color: const Color(0xFFFFFBF2),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    heading,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: WatotoColors.deep,
                    ),
                  ),
                ),
                Semantics(
                  label: heading,
                  toggled: consent.aiFeatures,
                  child: Switch(
                    key: const ValueKey('ai-coach-consent-toggle'),
                    value: consent.aiFeatures,
                    onChanged: (v) => ref
                        .read(sessionProvider.notifier)
                        .saveConsent(consent.copyWith(aiFeatures: v)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              briefing.strengthSummary,
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              briefing.focusSummary,
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              subheading,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: WatotoColors.mango,
              ),
            ),
            const SizedBox(height: 6),
            for (int i = 0; i < briefing.offlineActivities.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: InkWell(
                  key: ValueKey('ai-coach-activity-$i'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final text = briefing.offlineActivities[i];
                    await Clipboard.setData(ClipboardData(text: text));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(text)),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 6,
                    ),
                    child: Text(
                      briefing.offlineActivities[i],
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoicePreviewCard extends ConsumerStatefulWidget {
  const _VoicePreviewCard();

  @override
  ConsumerState<_VoicePreviewCard> createState() => _VoicePreviewCardState();
}

class _VoicePreviewCardState extends ConsumerState<_VoicePreviewCard> {
  String? _testingLang;
  String? _statusLine;
  bool _statusMissing = false;

  static const _samples = <String, ({String flag, String label, String text})>{
    'en': (
      flag: '🇬🇧',
      label: 'English',
      text: 'Hello! Ready to learn and play today?',
    ),
    'sw': (
      flag: '🇹🇿',
      label: 'Kiswahili',
      text: 'Habari! Uko tayari kujifunza na kucheza leo?',
    ),
    'fr': (
      flag: '🇫🇷',
      label: 'Français',
      text: "Bonjour ! Prêt à apprendre et jouer aujourd'hui ?",
    ),
  };

  Future<void> _preview(String langCode) async {
    if (_testingLang != null) return;
    final uiLang = ref.read(localeProvider).languageCode;
    final narrationOn = ref.read(narrationProvider);
    if (!narrationOn) {
      setState(() {
        _statusMissing = true;
        _statusLine = switch (uiLang) {
          'sw' => 'Washa "Soma kwa Sauti" juu ili ujaribu sauti.',
          'fr' => 'Activez la lecture vocale ci-dessus pour tester la voix.',
          _ => 'Turn on Read Aloud above to preview voices.',
        };
      });
      return;
    }

    setState(() {
      _testingLang = langCode;
      _statusLine = null;
      _statusMissing = false;
    });
    final ctrl = ref.read(narrationProvider.notifier);
    final resolved = await ctrl.resolvedLocaleFor(langCode);
    if (!mounted) return;
    if (resolved == null) {
      final langLabel = _samples[langCode]!.label;
      setState(() {
        _testingLang = null;
        _statusMissing = true;
        _statusLine = switch (uiLang) {
          'sw' =>
            'Hakuna sauti ya $langLabel kwenye kifaa hiki — manukuu yataonekana.',
          'fr' =>
            'Aucune voix $langLabel sur cet appareil — les sous-titres restent actifs.',
          _ =>
            'No $langLabel voice on this device — on-screen captions remain active.',
        };
      });
      return;
    }

    await ctrl.speak(_samples[langCode]!.text, langCode);
    if (!mounted) return;
    final voiceName = ctrl.selectedVoiceName(langCode);
    final activeText = voiceName != null ? '$voiceName ($resolved)' : resolved;
    setState(() {
      _testingLang = null;
      _statusMissing = false;
      _statusLine = switch (uiLang) {
        'sw' => '✓ Sauti inayotumika: $activeText',
        'fr' => '✓ Voix active : $activeText',
        _ => '✓ Active voice: $activeText',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider).languageCode;
    final title = switch (locale) {
      'sw' => '🔊 Jaribu Sauti ya Kusoma (EN / SW / FR)',
      'fr' => '🔊 Tester la Voix de Narration (EN / SW / FR)',
      _ => '🔊 Test Narration Voice (EN / SW / FR)',
    };
    final subtitle = switch (locale) {
      'sw' => 'Gusa lugha kusikia sauti ya kifaa kabla mtoto hajacheza.',
      'fr' =>
        'Touchez une langue pour vérifier la voix active avant de jouer.',
      _ =>
        'Tap a language to hear which voice speaks on this device before play.',
    };

    return Card(
      key: const ValueKey('voice-preview-card'),
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _samples.entries)
                  ActionChip(
                    key: ValueKey('voice-preview-${entry.key}'),
                    avatar: Icon(
                      _testingLang == entry.key
                          ? Icons.graphic_eq_rounded
                          : Icons.volume_up_rounded,
                      size: 16,
                      color: WatotoColors.sky,
                    ),
                    label: Text(
                      '${entry.value.flag} ${entry.value.label}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: WatotoColors.deep,
                      ),
                    ),
                    onPressed: _testingLang != null
                        ? null
                        : () => _preview(entry.key),
                  ),
              ],
            ),
            if (_statusLine != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusLine!,
                key: const ValueKey('voice-preview-status'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _statusMissing ? WatotoColors.berry : WatotoColors.leaf,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VoicePackCard extends ConsumerStatefulWidget {
  const _VoicePackCard();

  @override
  ConsumerState<_VoicePackCard> createState() => _VoicePackCardState();
}

class _VoicePackCardState extends ConsumerState<_VoicePackCard> {
  String? _busyLang;

  Future<void> _download(String langCode) async {
    if (_busyLang != null) return;
    setState(() => _busyLang = langCode);
    try {
      final svc = ref.read(voicePackServiceProvider);
      final count = await svc.downloadAndInstall(langCode);
      ref.read(voicePackTickProvider.notifier).state++;
      if (!mounted) return;
      final locale = ref.read(localeProvider).languageCode;
      final okMsg = switch (locale) {
        'sw' => 'Kifurushi cha sauti ($langCode) kimesakinishwa ($count).',
        'fr' => 'Pack vocal ($langCode) installé ($count extraits).',
        _ => 'Installed $langCode neural voice pack ($count clips).',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(okMsg)),
      );
    } catch (_) {
      if (!mounted) return;
      final locale = ref.read(localeProvider).languageCode;
      final errMsg = switch (locale) {
        'sw' =>
          'Imeshindwa kupakua kifurushi cha sauti. Sauti ya kifaa itaendelea kutumika.',
        'fr' =>
          'Téléchargement indisponible pour le moment. La voix de l’appareil reste active.',
        _ =>
          'Voice pack unavailable right now. On-device voice narration remains active.',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg)),
      );
    } finally {
      if (mounted) setState(() => _busyLang = null);
    }
  }

  Future<void> _remove(String langCode) async {
    if (_busyLang != null) return;
    setState(() => _busyLang = langCode);
    try {
      await ref.read(voicePackServiceProvider).removePack(langCode);
      ref.read(voicePackTickProvider.notifier).state++;
    } finally {
      if (mounted) setState(() => _busyLang = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(voicePackTickProvider);
    final svc = ref.watch(voicePackServiceProvider);
    if (!svc.isSupported) return const SizedBox.shrink();
    final locale = ref.watch(localeProvider).languageCode;
    final title = switch (locale) {
      'sw' => '🎙️ Sauti za Neural Nje ya Mtandao (EN / SW / FR)',
      'fr' => '🎙️ Voix Neuronales Hors Ligne (EN / SW / FR)',
      _ => '🎙️ Offline Neural Voice Packs (EN / SW / FR)',
    };
    final subtitle = switch (locale) {
      'sw' => 'Pakua sauti za studio kwenye Wi-Fi ili kufanya kazi bila mtandao.',
      'fr' => 'Téléchargez les voix studio en Wi-Fi pour une lecture hors ligne.',
      _ => 'Download studio neural voices over Wi-Fi for offline narration.',
    };

    return Card(
      key: const ValueKey('voice-pack-card'),
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in voicePackCatalog)
                  Builder(
                    builder: (context) {
                      final installed = svc.isInstalled(entry.langCode);
                      final busy = _busyLang == entry.langCode;
                      final label = installed
                          ? '${entry.langCode.toUpperCase()} ✓ (${svc.installedClipCount(entry.langCode)})'
                          : '${entry.langCode.toUpperCase()} · ${entry.voiceName}';
                      return ActionChip(
                        key: ValueKey('voice-pack-chip-${entry.langCode}'),
                        avatar: Icon(
                          busy
                              ? Icons.hourglass_top
                              : (installed
                                    ? Icons.check_circle
                                    : Icons.cloud_download_outlined),
                          size: 16,
                          color: installed
                              ? WatotoColors.leaf
                              : WatotoColors.sky,
                        ),
                        label: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: WatotoColors.deep,
                          ),
                        ),
                        onPressed: busy
                            ? null
                            : () => installed
                                  ? _remove(entry.langCode)
                                  : _download(entry.langCode),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LearningComfortCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(accessibilitySettingsProvider);
    final notifier = ref.read(accessibilitySettingsProvider.notifier);
    final calmActive = settings.calmMode || ref.watch(reducedMotionProvider);
    final dyslexiaActive =
        settings.dyslexiaFont || ref.watch(dyslexiaFriendlyProvider);
    final lang = ref.watch(localeProvider).languageCode;

    final heading = switch (lang) {
      'sw' => 'Faraja ya Kujifunza na Ufikivu',
      'fr' => 'Confort d’Apprentissage et Accessibilité',
      _ => 'Learning Comfort & Accessibility',
    };
    final calmTitle = switch (lang) {
      'sw' => 'Hali ya Utulivu',
      'fr' => 'Mode Calme',
      _ => 'Calm / Low-Stimulation Mode',
    };
    final calmBody = switch (lang) {
      'sw' => 'Hupunguza michezo ya kasi na mapambo yanayoruka',
      'fr' => 'Réduit les confettis et les animations rapides',
      _ => 'Reduces confetti and fast animations',
    };
    final dysTitle = switch (lang) {
      'sw' => 'Nafasi Rahisi ya Kusoma',
      'fr' => 'Espacement Confort Lecture',
      _ => 'Dyslexia-Friendly Spacing',
    };
    final dysBody = switch (lang) {
      'sw' => 'Huongeza nafasi kati ya herufi ili kusoma kwa urahisi',
      'fr' => 'Augmente l’espacement des lettres pour faciliter la lecture',
      _ => 'Increases letter spacing for reading',
    };
    final slowTitle = switch (lang) {
      'sw' => 'Usimulizi wa Polepole (0.8x)',
      'fr' => 'Narration Plus Lente (0,8x)',
      _ => 'Slower Narration (0.8x)',
    };
    final slowBody = switch (lang) {
      'sw' => 'Kasi rahisi kwa wanaoanza kusoma',
      'fr' => 'Rythme plus doux pour les jeunes lecteurs',
      _ => 'Easier pace for early readers',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(calmTitle),
              subtitle: Text(calmBody),
              value: calmActive,
              onChanged: (v) {
                notifier.toggleCalmMode(v);
                ref.read(reducedMotionProvider.notifier).set(v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(dysTitle),
              subtitle: Text(dysBody),
              value: dyslexiaActive,
              onChanged: (v) {
                notifier.toggleDyslexiaFont(v);
                ref.read(dyslexiaFriendlyProvider.notifier).set(v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(slowTitle),
              subtitle: Text(slowBody),
              value: settings.slowNarration,
              onChanged: notifier.toggleSlowNarration,
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyCard extends StatelessWidget {
  const _WeeklyCard({
    required this.nickname,
    required this.emoji,
    required this.snap,
    required this.l10n,
  });

  final String nickname;
  final String emoji;
  final WeeklySnapshot snap;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final summary = snap.activities == 0
        ? l10n.weeklySnapshotEmpty
        : l10n.weeklySnapshotBody(
            snap.lessonsThisWeek,
            snap.starsEarned,
            snap.activeDays,
          );
    return Card(
      child: ListTile(
        leading: Text(emoji, style: const TextStyle(fontSize: 28)),
        title: Text(
          nickname,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(summary),
        trailing: snap.activities == 0
            ? null
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${snap.activities}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: WatotoColors.mango,
                    ),
                  ),
                  Text(
                    l10n.weeklyActivities,
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
      ),
    );
  }
}

class _OfflineCurriculumPackCard extends ConsumerWidget {
  const _OfflineCurriculumPackCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider).languageCode;
    final libCount = ref.watch(libraryProvider).maybeWhen(
          data: (repo) => repo.all.length,
          orElse: () => 684,
        );
    final title = switch (lang) {
      'sw' => '📦 Maktaba Nje ya Mtandao ($libCount shughuli ziko tayari)',
      'fr' => '📦 Bibliothèque Hors Ligne ($libCount activités prêtes)',
      _ => '📦 Offline Curriculum Ready ($libCount activities bundled)',
    };
    final body = switch (lang) {
      'sw' =>
        'Masomo yote, maswali, na hadithi za EN / SW / FR zimehifadhiwa kwenye kifaa hiki kwa safari bila mtandao.',
      'fr' =>
        'Toutes les leçons, quiz et histoires EN / SW / FR sont inclus sur cet appareil et fonctionnent sans connexion.',
      _ =>
        'All EN / SW / FR lessons, quizzes, and storybooks are stored on this device for flights and offline play.',
    };

    return Card(
      key: const ValueKey('offline-pack-card'),
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              body,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}

class _MicroSkillDiagnosticsCard extends ConsumerWidget {
  const _MicroSkillDiagnosticsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(offlineStoreProvider);
    final lang = ref.watch(localeProvider).languageCode;
    final child = ref.watch(activeChildProvider) ??
        (store.children.isNotEmpty ? store.children.first : null);
    if (child == null) return const SizedBox.shrink();

    final heading = switch (lang) {
      'sw' => '🎯 Uchambuzi wa Stadi Ndogo · ${child.nickname}',
      'fr' => '🎯 Diagnostic des Micro-Compétences · ${child.nickname}',
      _ => '🎯 Micro-Skill Diagnostics · ${child.nickname}',
    };
    final focusTag = switch (lang) {
      'sw' => 'Zingatia',
      'fr' => 'À renforcer',
      _ => 'Focus',
    };

    return ref.watch(libraryProvider).maybeWhen(
          data: (repo) {
            final stats = computeMicroSkillDiagnostics(
              items: repo.all,
              records: store.reviewRecords(child.id),
            );
            if (stats.isEmpty) return const SizedBox.shrink();
            return Card(
              key: const ValueKey('micro-skill-card'),
              margin: const EdgeInsets.only(top: 6, bottom: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: WatotoColors.deep,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in stats)
                          Chip(
                            backgroundColor: s.needsFocus
                                ? WatotoColors.berry.withValues(alpha: 0.14)
                                : WatotoColors.leaf.withValues(alpha: 0.14),
                            label: Text(
                              s.needsFocus
                                  ? '${s.label}: ${s.accuracyPct}% ($focusTag)'
                                  : '${s.label}: ${s.accuracyPct}%',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
          orElse: () => const SizedBox.shrink(),
        );
  }
}

