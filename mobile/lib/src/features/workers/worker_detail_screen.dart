import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/report_sheet.dart';

const _verificationLabel = {
  'account_verified': TP('Account verified', 'Akaunti imethibitishwa'),
  'identity_verified': TP('ID verified', 'ID imethibitishwa'),
  'skill_verified': TP('Skill verified', 'Ujuzi umethibitishwa'),
  'trusted_worker': TP('Trusted worker', 'Mfanyakazi wa kuaminika'),
};

class WorkerDetailScreen extends ConsumerWidget {
  const WorkerDetailScreen({super.key, required this.workerId});
  final String workerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final worker = ref.watch(workerProvider(workerId));
    final reviews = ref.watch(workerReviewsProvider(workerId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/workers'),
        ),
      ),
      body: SafeArea(
        child: worker.when(
          loading: () =>
              const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
          error: (e, __) => Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorNote(
              const TP(
                'That worker is no longer available.',
                'Mfanyakazi huyo hayupo tena.',
              )(lang),
              retryLabel: const TP('Browse workers', 'Angalia wafanyakazi')(
                lang,
              ),
              onRetry: () => context.go('/workers'),
            ),
          ),
          data: (w) => _body(context, ref, w, reviews, lang),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    Worker w,
    AsyncValue<List<Review>> reviews,
    Lang lang,
  ) {
    final c = context.kazi;
    final first = w.name.split(' ').first;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        _Hero(worker: w, lang: lang),
        const SizedBox(height: 22),

        if (w.record != null) ...[
          SectionHeader(const TP('Track record', 'Rekodi ya kazi')(lang)),
          _TrackRecord(record: w.record!, name: first, lang: lang),
          const SizedBox(height: 22),
        ],

        SectionHeader(const TP('Reliability', 'Uaminifu')(lang)),
        KaziCard(
          child: Column(
            children: [
              MeterRow(
                label: const TP('Completion rate', 'Kiwango cha kukamilisha')(
                  lang,
                ),
                value: w.completionRate,
              ),
              MeterRow(label: S.onTime(lang), value: w.onTimeRate),
              MeterRow(
                label: S.repeatCustomers(lang),
                value: w.repeatCustomerRate,
                accent: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        SectionHeader(S.skills(lang)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in w.skills)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.surface2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.name(lang == Lang.sw),
                      style: sans(12.5, weight: 700, color: c.ink),
                    ),
                    if (s.verified) ...[
                      const SizedBox(width: 5),
                      Icon(Icons.check_rounded, size: 13, color: c.brand),
                    ],
                  ],
                ),
              ),
          ],
        ),

        if (w.priceItems.isNotEmpty) ...[
          const SizedBox(height: 22),
          SectionHeader(S.prices(lang)),
          KaziCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < w.priceItems.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      border: i < w.priceItems.length - 1
                          ? Border(bottom: BorderSide(color: c.line))
                          : null,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            w.priceItems[i].label,
                            style: sans(13.5, weight: 600, color: c.ink),
                          ),
                        ),
                        Text(
                          tsh(w.priceItems[i].amount),
                          style: sans(13.5, weight: 800, color: c.ink),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 22),
        Center(
          child: TextButton(
            onPressed: () => showReportSheet(
              context,
              subjectId: w.userId,
              subjectName: w.name.split(' ').first,
            ),
            child: Text(
              TP(
                'Report ${w.name.split(' ').first}',
                'Ripoti ${w.name.split(' ').first}',
              )(lang),
              style: sans(13, weight: 700, color: c.ink3),
            ),
          ),
        ),

        const SizedBox(height: 12),
        SectionHeader(S.reviews(lang)),
        reviews.when(
          loading: () => const LoadingBlock(height: 80),
          error: (_, __) => const SizedBox.shrink(),
          data: (rows) => rows.isEmpty
              ? Text(S.noReviews(lang), style: sans(14, color: c.ink3))
              : Column(
                  children: [
                    // The latest three; the rest on request. A profile with
                    // dozens of reviews was a page that never ended.
                    for (final r in rows.take(3)) _ReviewCard(r),
                    if (rows.length > 3)
                      TextButton(
                        key: const Key('all-reviews'),
                        onPressed: () => _showAllReviews(context, rows, lang),
                        child: Text(
                          TP(
                            'See all ${rows.length} reviews',
                            'Tazama maoni yote ${rows.length}',
                          )(lang),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.r);
  final Review r;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KaziCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    r.authorName,
                    style: sans(13.5, weight: 700, color: c.ink),
                  ),
                ),
                for (var i = 0; i < r.rating; i++)
                  Icon(Icons.star_rounded, size: 14, color: c.accent),
              ],
            ),
            if (r.comment != null) ...[
              const SizedBox(height: 8),
              Text(
                '"${r.comment}"',
                style: sans(13, color: c.ink2, height: 1.55),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _showAllReviews(
  BuildContext context,
  List<Review> rows,
  Lang lang,
) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(
            TP('${rows.length} reviews', 'Maoni ${rows.length}')(lang),
            style: display(20, weight: 700, color: sheet.kazi.ink),
          ),
          const SizedBox(height: 12),
          for (final r in rows) _ReviewCard(r),
        ],
      ),
    ),
  );
}

/// Photo, name, badge, availability and stars: who this is, at a glance.
class _Hero extends ConsumerWidget {
  const _Hero({required this.worker, required this.lang});

  final Worker worker;
  final Lang lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final w = worker;
    // The same four states as the worker list: "Active now" only when the
    // app has been heard from lately; "Available" is the switch left on (from
    // the website, say) — available, just not proven present this minute.
    final (dot, status) = switch (w.presence) {
      'active' => (c.success, const TP('Active now', 'Yupo mtandaoni')),
      'available' => (c.success, const TP('Available', 'Anapatikana')),
      'on_a_job' => (c.accent, const TP('On another job', 'Ana kazi nyingine')),
      _ => (c.ink3, const TP('Offline', 'Hayupo')),
    };
    final since = w.record?.memberSince;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.card + 4),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Avatar(
                    w.initials,
                    imageUrl: w.avatarUrl == null
                        ? null
                        : ref.read(apiProvider).mediaUrl(w.avatarUrl!),
                    tone: true,
                    size: 78,
                  ),
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 3),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(w.name, style: display(22, weight: 700, color: c.ink)),
                    const SizedBox(height: 4),
                    Text(
                      status(lang),
                      style: sans(13, weight: 700, color: dot),
                    ),
                    if (w.verification != null) ...[
                      const SizedBox(height: 8),
                      KaziPill(
                        (_verificationLabel[w.verification] ??
                            TP(w.verification!, w.verification!))(lang),
                        icon: Icons.verified_rounded,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (w.headline.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              w.headline,
              style: sans(14, weight: 600, color: c.ink2, height: 1.45),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.star_rounded, size: 22, color: c.accent),
              const SizedBox(width: 4),
              Text(
                w.ratingCount == 0 ? '—' : w.rating.toStringAsFixed(1),
                style: sans(17, weight: 800, color: c.ink),
              ),
              const SizedBox(width: 6),
              Text(
                w.ratingCount == 0
                    ? const TP('No ratings yet', 'Bado hajapimwa')(lang)
                    : TP(
                        '${w.ratingCount} ${w.ratingCount == 1 ? 'rating' : 'ratings'}',
                        'Tathmini ${w.ratingCount}',
                      )(lang),
                style: sans(13, weight: 600, color: c.ink3),
              ),
              const Spacer(),
              if (since != null)
                Text(
                  TP(
                    'Since ${monthYear(since, Lang.en)}',
                    'Tangu ${monthYear(since, Lang.sw)}',
                  )(lang),
                  style: sans(12.5, weight: 600, color: c.ink3),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Jobs taken, completed, not completed and reports, as four tiles. Problems
/// are coloured only when there are some: a clean record reads clean.
class _TrackRecord extends StatelessWidget {
  const _TrackRecord({
    required this.record,
    required this.name,
    required this.lang,
  });

  final WorkerRecord record;
  final String name;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final r = record;
    final missed = <String>[
      if (r.cancelledByWorker > 0)
        TP(
          '${r.cancelledByWorker} cancelled',
          '${r.cancelledByWorker} alizositisha',
        )(lang),
      if (r.noShows > 0)
        TP(
          '${r.noShows} no-show${r.noShows == 1 ? '' : 's'}',
          '${r.noShows} hakufika',
        )(lang),
    ].join(' · ');
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _Tile(
                key: const Key('record-taken'),
                value: r.taken,
                label: const TP('Jobs taken', 'Kazi alizochukua')(lang),
                note: r.inProgress > 0
                    ? TP(
                        '${r.inProgress} in progress',
                        '${r.inProgress} zinaendelea',
                      )(lang)
                    : null,
                icon: Icons.work_outline_rounded,
                tone: c.ink,
                soft: c.surface2,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Tile(
                key: const Key('record-completed'),
                value: r.completed,
                label: const TP('Completed', 'Zilizokamilika')(lang),
                icon: Icons.check_circle_outline_rounded,
                tone: c.success,
                soft: c.successSoft,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _Tile(
                key: const Key('record-not-completed'),
                value: r.notCompleted,
                label: const TP('Not completed', 'Hazikukamilika')(lang),
                note: missed.isEmpty ? null : missed,
                icon: Icons.do_not_disturb_on_outlined,
                tone: r.notCompleted > 0 ? c.accentInk : c.ink3,
                soft: r.notCompleted > 0 ? c.accentSoft : c.surface2,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Tile(
                key: const Key('record-reports'),
                value: r.reports,
                label: const TP('Reports', 'Ripoti')(lang),
                note: r.reports == 0
                    ? const TP('None', 'Hakuna')(lang)
                    : const TP('Reviewed by KAZI', 'Zinakaguliwa na KAZI')(
                        lang,
                      ),
                icon: Icons.flag_outlined,
                tone: r.reports > 0 ? c.danger : c.ink3,
                soft: r.reports > 0 ? c.dangerSoft : c.surface2,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    required this.tone,
    required this.soft,
    this.note,
  });

  final int value;
  final String label;
  final String? note;
  final IconData icon;
  final Color tone;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Semantics(
      label: '$label: $value${note == null ? '' : ', $note'}',
      excludeSemantics: true,
      child: Container(
        height: 134,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(KaziRadius.card),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: tone),
            ),
            const Spacer(),
            Text(
              '$value',
              style: sans(
                24,
                weight: 800,
                color: c.ink,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(12.5, weight: 700, color: c.ink2),
            ),
            if (note != null)
              Text(
                note!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(11.5, weight: 600, color: tone),
              ),
          ],
        ),
      ),
    );
  }
}
