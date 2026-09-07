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
          onPressed: () => context.canPop() ? context.pop() : context.go('/workers'),
        ),
      ),
      body: SafeArea(
        child: worker.when(
          loading: () => const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
          error: (e, __) => Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorNote(
              const TP(
                'That worker is no longer available.',
                'Mfanyakazi huyo hayupo tena.',
              )(lang),
              retryLabel: const TP('Browse workers', 'Angalia wafanyakazi')(lang),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Row(
          children: [
            Avatar(w.initials, tone: true, size: 74),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(w.name, style: display(21, weight: 700, color: c.ink)),
                  if (w.verification != null) ...[
                    const SizedBox(height: 7),
                    KaziPill(
                      (_verificationLabel[w.verification] ??
                          TP(w.verification!, w.verification!))(lang),
                      icon: Icons.verified_rounded,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(w.headline, style: sans(12.5, weight: 600, color: c.ink2)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        Row(
          children: [
            Expanded(child: _stat(context, w.rating.toStringAsFixed(2), S.rating(lang))),
            const SizedBox(width: 9),
            Expanded(child: _stat(context, '${w.completedJobs}', S.jobs(lang))),
            const SizedBox(width: 9),
            Expanded(
              child: _stat(
                context,
                '${(w.completionRate * 100).round()}%',
                S.completion(lang),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        KaziCard(
          child: Column(
            children: [
              MeterRow(
                label: const TP('Completion rate', 'Kiwango cha kukamilisha')(lang),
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
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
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
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
              TP('Report ${w.name.split(' ').first}',
                  'Ripoti ${w.name.split(' ').first}')(lang),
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
                    for (final r in rows)
                      Padding(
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
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String value, String label) {
    final c = context.kazi;
    return KaziCard(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 10),
      child: Column(
        children: [
          Text(value, style: sans(20, weight: 800, color: c.ink)),
          const SizedBox(height: 5),
          Text(label, style: sans(10.5, weight: 600, color: c.ink3)),
        ],
      ),
    );
  }
}
