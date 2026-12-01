import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/markdown_lite.dart';
import '../../core/widgets/watoto_status_views.dart';
import '../../l10n/gen/app_localizations.dart';

/// Curriculum guides for grown-ups — the full teaching packages behind the
/// app's playable content (lesson plans, worksheets, quizzes with answer
/// keys, reading-level guides, early-years development guides). Converted
/// from the source curriculum documents by tool/convert_guides.py and bundled
/// under assets/guides/ with lazy-loaded Kiswahili (`guides_sw.json`) and
/// French (`guides_fr.json`) translations; browsed from the PIN-gated Parent Zone.
class GuideDoc {
  const GuideDoc({
    required this.id,
    required this.title,
    required this.emoji,
    required this.asset,
    this.inlineMarkdown,
  });

  final String id;
  final String title;
  final String emoji;
  final String asset;

  /// Pre-loaded localized Markdown body when running in `sw` or `fr`, or null
  /// in English where individual `.md` assets load lazily on demand.
  final String? inlineMarkdown;

  factory GuideDoc.fromJson(Map<String, dynamic> j) => GuideDoc(
    id: j['id'] as String,
    title: j['title'] as String,
    emoji: j['emoji'] as String? ?? '📄',
    asset: j['asset'] as String,
  );

  GuideDoc localized({String? localizedTitle, String? markdownBody}) =>
      GuideDoc(
        id: id,
        title: (localizedTitle != null && localizedTitle.isNotEmpty)
            ? localizedTitle
            : title,
        emoji: emoji,
        asset: asset,
        inlineMarkdown: markdownBody ?? inlineMarkdown,
      );

  Future<String> loadMarkdown() async {
    final inline = inlineMarkdown;
    if (inline != null && inline.isNotEmpty) return inline;
    return rootBundle.loadString(asset);
  }
}

class GuideGroup {
  const GuideGroup({
    required this.band,
    required this.title,
    required this.docs,
  });

  final String band;
  final String title;
  final List<GuideDoc> docs;

  factory GuideGroup.fromJson(Map<String, dynamic> j) => GuideGroup(
    band: j['band'] as String,
    title: j['title'] as String,
    docs: ((j['docs'] as List?) ?? const [])
        .map((d) => GuideDoc.fromJson(d as Map<String, dynamic>))
        .toList(),
  );
}

class GuidesRepository {
  GuidesRepository(this.groups, {this.locale = 'en'})
    : byId = {
        for (final g in groups)
          for (final d in g.docs) d.id: d,
      };

  final List<GuideGroup> groups;
  final Map<String, GuideDoc> byId;
  final String locale;

  static Future<GuidesRepository> load({String locale = 'en'}) async {
    final raw = await rootBundle.loadString(
      'assets/guides/guides_manifest.json',
    );
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final baseGroups = ((json['groups'] as List?) ?? const [])
        .map((g) => GuideGroup.fromJson(g as Map<String, dynamic>))
        .toList();

    final lang = locale.toLowerCase();
    if (lang != 'sw' && lang != 'fr') {
      return GuidesRepository(baseGroups, locale: 'en');
    }

    try {
      final rawL10n = await rootBundle.loadString(
        'assets/guides/guides_$lang.json',
      );
      final bundle = jsonDecode(rawL10n) as Map<String, dynamic>;
      final groupTitles =
          (bundle['groups'] as Map?)?.cast<String, dynamic>() ?? const {};
      final docTitles =
          (bundle['titles'] as Map?)?.cast<String, dynamic>() ?? const {};
      final bodies =
          (bundle['bodies'] as Map?)?.cast<String, dynamic>() ?? const {};

      final localizedGroups = [
        for (final g in baseGroups)
          GuideGroup(
            band: g.band,
            title: (groupTitles[g.band] as String?) ?? g.title,
            docs: [
              for (final d in g.docs)
                d.localized(
                  localizedTitle: docTitles[d.id] as String?,
                  markdownBody: bodies[d.id] as String?,
                ),
            ],
          ),
      ];
      return GuidesRepository(localizedGroups, locale: lang);
    } on Object {
      return GuidesRepository(baseGroups, locale: 'en');
    }
  }
}

final guidesProvider = FutureProvider.family<GuidesRepository, String>(
  (_, locale) => GuidesRepository.load(locale: locale),
);

// ------------------------------------------------------------------- list

/// The guides library, grouped by age band with instant search filtering.
/// Parent Zone → Curriculum Guides.
class GuidesScreen extends ConsumerStatefulWidget {
  const GuidesScreen({super.key});

  @override
  ConsumerState<GuidesScreen> createState() => _GuidesScreenState();
}

class _GuidesScreenState extends ConsumerState<GuidesScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final guidesAsync = ref.watch(guidesProvider(lang));
    final searchHint = switch (lang) {
      'sw' => 'Tafuta miongozo, darasa au somo…',
      'fr' => 'Rechercher un guide, un âge ou une matière…',
      _ => 'Search guides, grade band, or subject…',
    };
    final emptySearchLabel = switch (lang) {
      'sw' => 'Hakuna mwongozo unaolingana na "$_query".',
      'fr' => 'Aucun guide ne correspond à « $_query ».',
      _ => 'No curriculum guides match "$_query".',
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.curriculumGuides)),
      body: SafeArea(
        child: guidesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => WatotoLoadError(
            onRetry: () => ref.invalidate(guidesProvider(lang)),
          ),
          data: (repo) {
            final q = _query.trim().toLowerCase();
            final filteredGroups = <GuideGroup>[
              for (final group in repo.groups)
                if (q.isEmpty || group.title.toLowerCase().contains(q))
                  group
                else
                  GuideGroup(
                    band: group.band,
                    title: group.title,
                    docs: [
                      for (final doc in group.docs)
                        if (doc.title.toLowerCase().contains(q) ||
                            doc.id.toLowerCase().contains(q) ||
                            (doc.inlineMarkdown?.toLowerCase().contains(q) ??
                                false))
                          doc,
                    ],
                  ),
            ].where((g) => g.docs.isNotEmpty).toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.curriculumGuidesIntro,
                    style: TextStyle(
                      fontSize: 14,
                      color: WatotoColors.deep.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextField(
                    key: const ValueKey('guides-search-field'),
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: searchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).deleteButtonTooltip,
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: WatotoColors.deep.withValues(alpha: 0.15),
                        ),
                      ),
                    ),
                  ),
                ),
                if (filteredGroups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        emptySearchLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: WatotoColors.deep.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ),
                for (final group in filteredGroups) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 6),
                    child: Text(
                      group.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ),
                  for (final doc in group.docs)
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: ListTile(
                        leading: Text(
                          doc.emoji,
                          style: const TextStyle(fontSize: 24),
                        ),
                        title: Text(
                          doc.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/parent/guides/${doc.id}'),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- doc

/// A single guide, rendered with the shared Markdown-lite viewer in the
/// family's active language (`en`, `sw`, or `fr`).
class GuideDocScreen extends ConsumerWidget {
  const GuideDocScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = Localizations.localeOf(context).languageCode;
    final guidesAsync = ref.watch(guidesProvider(lang));
    return guidesAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: SafeArea(
          child: WatotoLoadError(
            onRetry: () => ref.invalidate(guidesProvider(lang)),
          ),
        ),
      ),
      data: (repo) {
        final doc = repo.byId[id];
        if (doc == null) {
          return const WatotoNotFoundScreen();
        }
        return Scaffold(
          appBar: AppBar(title: Text(doc.title)),
          body: SafeArea(
            child: FutureBuilder<String>(
              future: doc.loadMarkdown(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: MarkdownLite.render(context, snap.data!),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
