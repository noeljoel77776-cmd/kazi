import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// Human label and colour for each job status.
({String label, PillTone tone}) statusDisplay(String status, Lang lang) {
  const labels = {
    'draft': TP('Draft', 'Rasimu'),
    'requested': TP('Requested', 'Imeombwa'),
    'matching': TP('Finding workers', 'Kutafuta wafanyakazi'),
    'bidding': TP('Taking bids', 'Inapokea bei'),
    'worker_selected': TP('Worker selected', 'Mfanyakazi amechaguliwa'),
    'worker_en_route': TP('On the way', 'Njiani'),
    'arrived': TP('Arrived', 'Amefika'),
    'in_progress': TP('In progress', 'Inaendelea'),
    'completed': TP('Completed', 'Imekamilika'),
    'payment_pending': TP('Awaiting payment', 'Inasubiri malipo'),
    'paid': TP('Paid', 'Imelipwa'),
    'disputed': TP('Disputed', 'Kuna mgogoro'),
    'cancelled': TP('Cancelled', 'Imesitishwa'),
  };
  final tone = switch (status) {
    'paid' || 'completed' => PillTone.success,
    'cancelled' || 'disputed' => PillTone.danger,
    'bidding' || 'matching' => PillTone.accent,
    _ => PillTone.brand,
  };
  return (label: (labels[status] ?? TP(status, status))(lang), tone: tone);
}

/// The five states a customer follows on the tracking timeline, in order.
const trackedStatuses = [
  'worker_selected',
  'worker_en_route',
  'arrived',
  'in_progress',
  'completed',
];

class JobCard extends ConsumerWidget {
  const JobCard({super.key, required this.job});
  final Job job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final display_ = statusDisplay(job.status, lang);

    return KaziCard(
      onTap: () => context.push('/jobs/${job.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(job.task, style: sans(15, weight: 700, color: c.ink)),
                    const SizedBox(height: 4),
                    Text(
                      '${job.service.name(lang == Lang.sw)} · ${job.address.line1}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(12.5, weight: 600, color: c.ink2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              KaziPill(display_.label, tone: display_.tone),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(job.reference, style: sans(12, weight: 600, color: c.ink3)),
              ),
              Text(
                job.agreedPrice != null
                    ? tsh(job.agreedPrice!)
                    : '${tsh(job.budgetMin)}–${amountOnly(job.budgetMax)}',
                style: sans(15, weight: 800, color: c.ink),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
