import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

const _monthsEn = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _monthsSw = [
  'Jan',
  'Feb',
  'Mac',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Ago',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

/// What a customer has spent on KAZI — and, first, anything still to pay.
class SpendingScreen extends ConsumerWidget {
  const SpendingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final async = ref.watch(spendingProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(const TP('Your spending', 'Matumizi yako')(lang)),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(spendingProvider.future),
        child: async.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(20),
            children: const [
              LoadingBlock(height: 160),
              SizedBox(height: 14),
              LoadingBlock(height: 200),
            ],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorNote('$e', onRetry: () => ref.invalidate(spendingProvider)),
            ],
          ),
          data: (s) => _Body(spending: s, lang: lang),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.spending, required this.lang});

  final Spending spending;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final s = spending;
    final sw = lang == Lang.sw;
    final change = s.lastMonth == 0
        ? null
        : (s.thisMonth - s.lastMonth) / s.lastMonth;
    final peak = s.byMonth.fold<int>(0, (m, e) => e.$2 > m ? e.$2 : m);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        if (s.toPay.isNotEmpty) ...[
          _ToPay(spending: s, lang: lang),
          const SizedBox(height: 18),
        ],

        // The headline: everything spent, then this month against last.
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KaziRadius.card + 4),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [context.brandFill, context.brandFillDeep],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                const TP('Spent on KAZI', 'Umetumia KAZI')(lang),
                style: sans(
                  13,
                  weight: 700,
                  color: Colors.white.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tsh(s.total),
                style: display(
                  34,
                  weight: 800,
                  color: Colors.white,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 4),
              Text(
                TP(
                  '${s.jobsPaid} ${s.jobsPaid == 1 ? 'job' : 'jobs'} paid · about ${tsh(s.average)} each',
                  'Kazi ${s.jobsPaid} zimelipwa · takriban ${tsh(s.average)} kila moja',
                )(lang),
                style: sans(
                  13,
                  weight: 600,
                  color: Colors.white.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _Mini(
                      label: const TP('This month', 'Mwezi huu')(lang),
                      value: tsh(s.thisMonth),
                    ),
                  ),
                  Expanded(
                    child: _Mini(
                      label: const TP('Last month', 'Mwezi uliopita')(lang),
                      value: tsh(s.lastMonth),
                    ),
                  ),
                ],
              ),
              if (change != null) ...[
                const SizedBox(height: 10),
                Text(
                  change >= 0
                      ? TP(
                          '${(change * 100).round()}% more than last month',
                          '${(change * 100).round()}% zaidi ya mwezi uliopita',
                        )(lang)
                      : TP(
                          '${(-change * 100).round()}% less than last month',
                          '${(-change * 100).round()}% chini ya mwezi uliopita',
                        )(lang),
                  style: sans(
                    12.5,
                    weight: 700,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 26),
        SectionHeader(
          const TP('Last six months', 'Miezi sita iliyopita')(lang),
        ),
        KaziCard(
          child: SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (month, total) in s.byMonth)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (total > 0)
                            Text(
                              total >= 1000
                                  ? '${(total / 1000).round()}k'
                                  : '$total',
                              style: sans(10.5, weight: 700, color: c.ink3),
                            ),
                          const SizedBox(height: 4),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeOutCubic,
                            height: peak == 0 ? 4 : 4 + 90 * total / peak,
                            decoration: BoxDecoration(
                              color: month == s.byMonth.last.$1
                                  ? c.brand
                                  : c.brandSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            (sw
                                ? _monthsSw
                                : _monthsEn)[int.parse(month.substring(5)) - 1],
                            style: sans(11.5, weight: 700, color: c.ink2),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        if (s.byService.isNotEmpty) ...[
          const SizedBox(height: 26),
          SectionHeader(const TP('By service', 'Kwa huduma')(lang)),
          KaziCard(
            child: Column(
              children: [
                for (final (slug, en, swName, total, jobs) in s.byService)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: c.brandSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            serviceIcon(slug),
                            size: 19,
                            color: c.brand,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sw ? swName : en,
                                style: sans(14.5, weight: 700, color: c.ink),
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: s.total == 0 ? 0 : total / s.total,
                                  minHeight: 5,
                                  backgroundColor: c.surface2,
                                  color: c.brand,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              tsh(total),
                              style: sans(14, weight: 800, color: c.ink),
                            ),
                            Text(
                              TP(
                                '$jobs ${jobs == 1 ? 'job' : 'jobs'}',
                                'kazi $jobs',
                              )(lang),
                              style: sans(12, color: c.ink3),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 26),
        SectionHeader(const TP('Payments', 'Malipo')(lang)),
        if (s.recent.isEmpty)
          EmptyState(const TP('Nothing paid yet.', 'Bado hakuna malipo.')(lang))
        else
          KaziCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, (jobId, task, en, swName, amount, status, date))
                    in s.recent.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.line, indent: 16),
                  ListTile(
                    onTap: () => context.push('/jobs/$jobId'),
                    title: Text(
                      task,
                      style: sans(14.5, weight: 700, color: c.ink),
                    ),
                    subtitle: Text(
                      '${sw ? swName : en} · ${shortDate(date)}',
                      style: sans(12.5, color: c.ink3),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          tsh(amount),
                          style:
                              sans(
                                14,
                                weight: 800,
                                color: status == 'refunded' ? c.ink3 : c.ink,
                              ).copyWith(
                                decoration: status == 'refunded'
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                        ),
                        if (status == 'refunded')
                          Text(
                            const TP('Refunded', 'Imerudishwa')(lang),
                            style: sans(11.5, weight: 700, color: c.success),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (s.refunded > 0) ...[
          const SizedBox(height: 10),
          Text(
            TP(
              '${tsh(s.refunded)} refunded to you — not counted as spent.',
              '${tsh(s.refunded)} umerudishiwa — haihesabiwi kama matumizi.',
            )(lang),
            style: sans(12.5, color: c.ink3),
          ),
        ],
      ],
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
      Text(
        label,
        style: sans(
          12,
          weight: 600,
          color: Colors.white.withValues(alpha: 0.75),
        ),
      ),
      const SizedBox(height: 2),
      Text(value, style: sans(16, weight: 800, color: Colors.white)),
    ],
  );
}

/// Work finished and waiting for this customer to pay — the worker is waiting.
class _ToPay extends StatelessWidget {
  const _ToPay({required this.spending, required this.lang});

  final Spending spending;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final s = spending;
    return Container(
      key: const Key('to-pay'),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(color: c.accent.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, color: c.accentInk, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    TP(
                      'To pay: ${tsh(s.toPayTotal)}',
                      'Ya kulipa: ${tsh(s.toPayTotal)}',
                    )(lang),
                    style: sans(15.5, weight: 800, color: c.accentInk),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              const TP(
                'Finished work waiting for you to pay. The worker is paid once you do.',
                'Kazi iliyokamilika inasubiri ulipe. Fundi analipwa ukishalipa.',
              )(lang),
              style: sans(12.5, color: c.accentInk, height: 1.4),
            ),
          ),
          const SizedBox(height: 6),
          for (final (jobId, task, amount) in s.toPay)
            ListTile(
              dense: true,
              title: Text(task, style: sans(14, weight: 700, color: c.ink)),
              trailing: FilledButton(
                onPressed: () => context.push('/jobs/$jobId'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
                child: Text(
                  TP('Pay ${tsh(amount)}', 'Lipa ${tsh(amount)}')(lang),
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
