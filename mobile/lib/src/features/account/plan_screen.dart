import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/mobile_money.dart';

/// Plan & fees: pay KAZI per job, or a monthly plan — KAZI Plus for
/// customers (no service fee), KAZI Pro for workers (keep 100%).
class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final async = ref.watch(billingProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(const TP('Plan & fees', 'Mpango na ada')(lang)),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(billingProvider.future),
        child: async.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(20),
            children: const [LoadingBlock(height: 220)],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorNote('$e', onRetry: () => ref.invalidate(billingProvider)),
            ],
          ),
          data: (b) => _PlanBody(billing: b, lang: lang),
        ),
      ),
    );
  }
}

class _PlanBody extends ConsumerStatefulWidget {
  const _PlanBody({required this.billing, required this.lang});

  final Billing billing;
  final Lang lang;

  @override
  ConsumerState<_PlanBody> createState() => _PlanBodyState();
}

class _PlanBodyState extends ConsumerState<_PlanBody> {
  bool _busy = false;
  String? _error;
  String _cycle = 'month';

  Future<void> _run(Future<Billing> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      HapticFeedback.mediumImpact();
      ref.invalidate(billingProvider);
      ref.invalidate(paymentQuoteProvider);
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(done)));
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _price =>
      _cycle == 'week' ? widget.billing.weekPrice : widget.billing.planPrice;

  String _per(Lang lang) => _cycle == 'week'
      ? const TP('week', 'wiki')(lang)
      : const TP('month', 'mwezi')(lang);

  Future<void> _subscribe() async {
    final lang = widget.lang;
    final b = widget.billing;
    final methods =
        ref.read(paymentMethodsProvider).valueOrNull ?? const <PaymentMethod>[];
    if (methods.isEmpty) {
      await showAddMobileMoney(context);
      ref.invalidate(paymentMethodsProvider);
      return;
    }
    final method =
        methods.where((m) => m.isDefault).firstOrNull ?? methods.first;
    final price = tsh(_price);
    final per = _per(lang);
    final trial = b.trialDays;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(TP('Start ${b.planName}?', 'Anza ${b.planName}?')(lang)),
        content: Text(
          trial > 0
              ? TP(
                  'The first $trial days are free — nothing is charged today. After that $price a $per from ${method.label} ${method.maskedRef}. Cancel before then and you pay nothing.',
                  'Siku $trial za kwanza ni bure — hakuna malipo leo. Baada ya hapo $price kwa $per kutoka ${method.label} ${method.maskedRef}. Sitisha kabla ya hapo na hulipi chochote.',
                )(lang)
              : TP(
                  '$price is charged to ${method.label} ${method.maskedRef} now, and again every $per. Cancel any time.',
                  '$price zitatozwa kwenye ${method.label} ${method.maskedRef} sasa, na kila $per. Sitisha wakati wowote.',
                )(lang),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(const TP('Not now', 'Si sasa')(lang)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(
              trial > 0
                  ? const TP('Start free', 'Anza bure')(lang)
                  : TP('Pay $price', 'Lipa $price')(lang),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => ref.read(apiProvider).subscribe(method.id, cycle: _cycle),
      TP('${b.planName} is on.', '${b.planName} imewashwa.')(lang),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final b = widget.billing;
    final lang = widget.lang;
    final worker = b.role == 'worker';
    final pct = '${(b.feeRate * 100).round()}%';
    final current = b.current;
    final saving = b.weekPrice > 0
        ? (100 - (100 * b.planPrice) / (b.weekPrice * 30 / 7)).round()
        : 0;

    final perJob = worker
        ? TP('KAZI keeps $pct of each job', 'KAZI inachukua $pct ya kila kazi')
        : TP(
            'A $pct service fee on each job',
            'Ada ya huduma ya $pct kwa kila kazi',
          );
    final perks = [
      worker
          ? const TP(
              'Keep 100% of every job — no commission',
              'Baki na 100% ya kila kazi — hakuna kamisheni',
            )
          : const TP(
              'No service fee on any job',
              'Hakuna ada ya huduma kwa kazi yoyote',
            ),
      if (b.breakEven > 0)
        worker
            ? TP(
                'Worth it once you earn ${tsh(b.breakEven)} a month',
                'Inafaa ukipata ${tsh(b.breakEven)} kwa mwezi',
              )
            : TP(
                'Worth it once you spend ${tsh(b.breakEven)} a month',
                'Inafaa ukitumia ${tsh(b.breakEven)} kwa mwezi',
              ),
      const TP('Cancel any time', 'Sitisha wakati wowote'),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Text(
          const TP('How do you want to pay KAZI?', 'Unataka kulipaje KAZI?')(
            lang,
          ),
          style: display(22, weight: 700, color: c.ink),
        ),
        const SizedBox(height: 6),
        Text(
          worker
              ? const TP(
                  'Choose per job, or a plan and keep everything you earn.',
                  'Chagua kwa kila kazi, au mpango na ubaki na kila unachopata.',
                )(lang)
              : const TP(
                  'Choose per job, or a plan with no fees on your jobs.',
                  'Chagua kwa kila kazi, au mpango bila ada kwa kazi zako.',
                )(lang),
          style: sans(14, color: c.ink2, height: 1.5),
        ),
        // Their own numbers: what fees cost them last month against the plan.
        if (current == null && b.feesLast30Days > 0) ...[
          const SizedBox(height: 16),
          Container(
            key: const Key('plan-savings'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(KaziRadius.card),
            ),
            child: Text(
              b.feesLast30Days > b.planPrice
                  ? TP(
                      'You paid ${tsh(b.feesLast30Days)} in fees in the last 30 days. With ${b.planName} you would have paid ${tsh(b.planPrice)} — and kept ${tsh(b.feesLast30Days - b.planPrice)}.',
                      'Ulilipa ${tsh(b.feesLast30Days)} za ada siku 30 zilizopita. Ukiwa na ${b.planName} ungelipa ${tsh(b.planPrice)} — na kubaki na ${tsh(b.feesLast30Days - b.planPrice)}.',
                    )(lang)
                  : TP(
                      'You paid ${tsh(b.feesLast30Days)} in fees in the last 30 days.',
                      'Ulilipa ${tsh(b.feesLast30Days)} za ada siku 30 zilizopita.',
                    )(lang),
              style: sans(14, weight: 700, color: c.accentInk, height: 1.45),
            ),
          ),
        ],
        const SizedBox(height: 18),
        _Option(
          key: const Key('plan-per-job'),
          selected: current == null,
          title: const TP('Pay per job', 'Lipa kwa kila kazi')(lang),
          price: const TP('No regular cost', 'Hakuna gharama ya kila mara')(
            lang,
          ),
          lines: [perJob(lang)],
        ),
        const SizedBox(height: 12),
        _Option(
          key: const Key('plan-monthly'),
          selected: current != null,
          highlight: true,
          badge: current == null && b.trialDays > 0
              ? TP(
                  'First ${b.trialDays} days free',
                  'Siku ${b.trialDays} za kwanza bure',
                )(lang)
              : null,
          title: b.planName,
          price: current != null
              ? TP(
                  '${tsh(current.price)} / ${current.cycle == 'week' ? 'week' : 'month'}',
                  '${tsh(current.price)} / ${current.cycle == 'week' ? 'wiki' : 'mwezi'}',
                )(lang)
              : TP(
                  '${tsh(_price)} / ${_per(lang)}',
                  '${tsh(_price)} / ${_per(lang)}',
                )(lang),
          lines: [for (final p in perks) p(lang)],
          footer: current != null
              ? null
              : SegmentedButton<String>(
                  key: const Key('plan-cycle'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: 'week',
                      label: Text(
                        TP(
                          'Weekly · ${tsh(b.weekPrice)}',
                          'Wiki · ${tsh(b.weekPrice)}',
                        )(lang),
                      ),
                    ),
                    ButtonSegment(
                      value: 'month',
                      label: Text(
                        saving > 0
                            ? TP(
                                'Monthly · save $saving%',
                                'Mwezi · okoa $saving%',
                              )(lang)
                            : const TP('Monthly', 'Mwezi')(lang),
                      ),
                    ),
                  ],
                  selected: {_cycle},
                  onSelectionChanged: (v) => setState(() => _cycle = v.first),
                ),
        ),
        const SizedBox(height: 18),
        if (_error != null) ...[ErrorNote(_error!), const SizedBox(height: 12)],
        if (current == null)
          FilledButton(
            key: const Key('plan-subscribe'),
            onPressed: _busy ? null : _subscribe,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            child: Text(
              b.trialDays > 0
                  ? TP(
                      'Try ${b.planName} free for ${b.trialDays} days',
                      'Jaribu ${b.planName} bure siku ${b.trialDays}',
                    )(lang)
                  : TP(
                      'Switch to ${b.planName} · ${tsh(_price)}',
                      'Hamia ${b.planName} · ${tsh(_price)}',
                    )(lang),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.successSoft,
              borderRadius: BorderRadius.circular(KaziRadius.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.trial
                      ? current.autoRenew
                            ? TP(
                                'Free until ${shortDate(current.renewsOrEndsAt)}',
                                'Bure hadi ${shortDate(current.renewsOrEndsAt)}',
                              )(lang)
                            : TP(
                                'Free trial ends on ${shortDate(current.renewsOrEndsAt)}',
                                'Majaribio ya bure yanaisha ${shortDate(current.renewsOrEndsAt)}',
                              )(lang)
                      : current.autoRenew
                      ? TP(
                          '${current.name} renews on ${shortDate(current.renewsOrEndsAt)}',
                          '${current.name} inaendelea tarehe ${shortDate(current.renewsOrEndsAt)}',
                        )(lang)
                      : TP(
                          '${current.name} ends on ${shortDate(current.renewsOrEndsAt)}',
                          '${current.name} inaisha tarehe ${shortDate(current.renewsOrEndsAt)}',
                        )(lang),
                  style: sans(15, weight: 800, color: c.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  !current.autoRenew
                      ? const TP(
                          'After that you pay per job again.',
                          'Baada ya hapo utalipa kwa kila kazi tena.',
                        )(lang)
                      : current.trial
                      ? TP(
                          'Then ${tsh(current.price)} each ${current.cycle == 'week' ? 'week' : 'month'}. Cancel before then and you pay nothing.',
                          'Kisha ${tsh(current.price)} kila ${current.cycle == 'week' ? 'wiki' : 'mwezi'}. Sitisha kabla ya hapo na hulipi chochote.',
                        )(lang)
                      : TP(
                          '${tsh(current.price)} is charged each ${current.cycle == 'week' ? 'week' : 'month'}.',
                          '${tsh(current.price)} zinatozwa kila ${current.cycle == 'week' ? 'wiki' : 'mwezi'}.',
                        )(lang),
                  style: sans(13, color: c.ink2),
                ),
                const SizedBox(height: 10),
                current.autoRenew
                    ? TextButton(
                        key: const Key('plan-cancel'),
                        onPressed: _busy
                            ? null
                            : () => _run(
                                () => ref.read(apiProvider).cancelPlan(),
                                const TP('It will not renew.', 'Haitaendelea.')(
                                  lang,
                                ),
                              ),
                        child: Text(
                          const TP('Cancel the plan', 'Sitisha mpango')(lang),
                        ),
                      )
                    : TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(
                                () => ref.read(apiProvider).resumePlan(),
                                const TP('It will renew.', 'Itaendelea.')(lang),
                              ),
                        child: Text(
                          const TP('Keep the plan', 'Endelea na mpango')(lang),
                        ),
                      ),
              ],
            ),
          ),
        if (b.charges.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionHeader(const TP('Plan payments', 'Malipo ya mpango')(lang)),
          KaziCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, (amount, status, date))
                    in b.charges.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.line, indent: 16),
                  ListTile(
                    title: Text(
                      shortDate(date),
                      style: sans(14, weight: 700, color: c.ink),
                    ),
                    trailing: Text(
                      status == 'paid'
                          ? tsh(amount)
                          : const TP('Failed', 'Imeshindwa')(lang),
                      style: sans(
                        14,
                        weight: 800,
                        color: status == 'paid' ? c.ink : c.danger,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.selected,
    required this.title,
    required this.price,
    required this.lines,
    this.highlight = false,
    this.badge,
    this.footer,
  });

  final bool selected;
  final bool highlight;
  final String title;
  final String price;
  final List<String> lines;
  final String? badge;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(
          color: selected ? c.brand : c.line,
          width: selected ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: display(18, weight: 800, color: c.ink),
                ),
              ),
              if (badge != null && !selected)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: sans(11.5, weight: 800, color: c.accentInk),
                  ),
                ),
              if (selected)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.brand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '✓',
                    style: sans(12, weight: 900, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            price,
            style: sans(15, weight: 800, color: highlight ? c.brand : c.ink2),
          ),
          const SizedBox(height: 10),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_rounded, size: 18, color: c.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l,
                      style: sans(13.5, color: c.ink2, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          if (footer != null) ...[
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: footer!),
          ],
        ],
      ),
    );
  }
}
