import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// What a worker has made: the week at a glance, what KAZI still owes them,
/// where it will be sent, and the job behind every shilling.
class EarningsScreen extends ConsumerStatefulWidget {
  const EarningsScreen({super.key});

  @override
  ConsumerState<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends ConsumerState<EarningsScreen> {
  /// owed / paid_out / refunded, or null for every job.
  String? _state;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final earnings = ref.watch(earningsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(const TP('Earnings', 'Mapato')(lang))),
      body: RefreshIndicator.adaptive(
        onRefresh: () async => ref.invalidate(earningsProvider),
        child: earnings.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(20),
            children: const [LoadingBlock(height: 160)],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorNote('$e', onRetry: () => ref.invalidate(earningsProvider)),
            ],
          ),
          data: (e) => e == null
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    EmptyState(
                      const TP(
                        'Set up your work profile to start earning.',
                        'Weka wasifu wako wa kazi uanze kupata mapato.',
                      )(lang),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    // The week, large: the number a worker checks most.
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [context.brandFill, context.brandFillDeep],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(KaziRadius.card),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            const TP('This week', 'Wiki hii')(lang),
                            style: sans(13, weight: 700, color: Colors.white70),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tsh(e.week),
                            style: display(
                              34,
                              weight: 800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _Mini(
                                  label: const TP('This month', 'Mwezi huu')(
                                    lang,
                                  ),
                                  value: tsh(e.month),
                                ),
                              ),
                              Expanded(
                                child: _Mini(
                                  label: const TP('All time', 'Jumla')(lang),
                                  value: tsh(e.allTime),
                                ),
                              ),
                              Expanded(
                                child: _Mini(
                                  label: const TP('Jobs done', 'Kazi')(lang),
                                  value: '${e.completedJobs}',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Money in transit, and where it lands.
                    KaziCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _Pair(
                                  label: const TP('Owed to you', 'Unadai'),
                                  value: tsh(e.owed),
                                  color: e.owed > 0 ? c.brand : c.ink,
                                ),
                              ),
                              Expanded(
                                child: _Pair(
                                  label: const TP('Paid out', 'Umelipwa'),
                                  value: tsh(e.paidOut),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: c.line),
                          const SizedBox(height: 12),
                          InkWell(
                            onTap: () => context.go('/account'),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.smartphone_rounded,
                                  size: 18,
                                  color: c.ink3,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    e.payoutTo == null
                                        ? const TP(
                                            'Add mobile money so KAZI can pay you',
                                            'Ongeza pesa ya simu ili KAZI ikulipe',
                                          )(lang)
                                        : TP(
                                            'Paid to ${e.payoutTo}',
                                            'Hulipwa kwa ${e.payoutTo}',
                                          )(lang),
                                    style: sans(
                                      13,
                                      weight: 700,
                                      color: e.payoutTo == null
                                          ? c.danger
                                          : c.ink2,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: c.ink3,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    SectionHeader(const TP('Jobs', 'Kazi')(lang)),
                    if (e.jobs.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (k, label) in [
                            (null, const TP('All', 'Zote')),
                            ('owed', const TP('On its way', 'Inakuja')),
                            ('paid_out', const TP('Paid out', 'Imelipwa')),
                            ('refunded', const TP('Refunded', 'Imerudishwa')),
                          ])
                            if (k == null || e.jobs.any((r) => r.state == k))
                              KaziChip(
                                label: k == null
                                    ? label(lang)
                                    : '${label(lang)} ${e.jobs.where((r) => r.state == k).length}',
                                selected: _state == k,
                                onTap: () => setState(() => _state = k),
                              ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (e.jobs.isEmpty)
                      EmptyState(
                        const TP(
                          'Paid jobs show up here.',
                          'Kazi zilizolipwa zitaonekana hapa.',
                        )(lang),
                      )
                    else
                      for (final r in e.jobs)
                        if (_state == null || r.state == _state) _Row(row: r),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: sans(11.5, weight: 700, color: Colors.white70)),
      const SizedBox(height: 2),
      Text(value, style: sans(14.5, weight: 800, color: Colors.white)),
    ],
  );
}

class _Pair extends ConsumerWidget {
  const _Pair({required this.label, required this.value, this.color});
  final TP label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label(ref.watch(langProvider)),
          style: sans(12, weight: 700, color: c.ink3),
        ),
        const SizedBox(height: 3),
        Text(value, style: display(20, weight: 800, color: color ?? c.ink)),
      ],
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.row});
  final EarningRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final (label, tone) = switch (row.state) {
      'paid_out' => (const TP('Paid out', 'Imelipwa'), PillTone.success),
      'refunded' => (const TP('Refunded', 'Imerudishwa'), PillTone.danger),
      _ => (const TP('On its way', 'Inakuja'), PillTone.accent),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KaziCard(
        onTap: () => context.push('/jobs/${row.jobId}'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.task,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(15, weight: 800, color: c.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${row.date == null ? '' : '${shortDate(row.date!.toLocal())} · '}'
                    '${TP('${tsh(row.price)} − ${tsh(row.fee)} fee', '${tsh(row.price)} − ada ${tsh(row.fee)}')(lang)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(12.5, weight: 600, color: c.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  tsh(row.takeHome),
                  style:
                      sans(
                        15,
                        weight: 800,
                        color: row.state == 'refunded' ? c.ink3 : c.ink,
                      ).copyWith(
                        decoration: row.state == 'refunded'
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
                const SizedBox(height: 4),
                KaziPill(label(lang), tone: tone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
