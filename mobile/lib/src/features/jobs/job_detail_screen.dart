import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/kazi_map.dart';
import '../../widgets/report_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bid_card.dart';
import 'chat_sheet.dart';
import 'dispatch_status.dart';
import 'job_card.dart';
import 'searching_map.dart';

/// What the assigned worker does next, by current status.
const _nextAction = {
  'worker_selected': ('worker_en_route', TP('Start the trip', 'Anza safari')),
  'worker_en_route': ('arrived', TP('Mark as arrived', 'Weka amefika')),
  'arrived': ('in_progress', TP('Start the job', 'Anza kazi')),
  'in_progress': ('completed', TP('Complete the job', 'Kamilisha kazi')),
};

class JobDetailScreen extends ConsumerStatefulWidget {
  const JobDetailScreen({super.key, required this.jobId});
  final String jobId;

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  Timer? _poll;
  bool _busy = false;
  String? _error;
  String? _focusedWorker;

  static const _liveStatuses = {
    'matching',
    'bidding',
    'worker_selected',
    'worker_en_route',
    'arrived',
    'in_progress',
  };

  @override
  void initState() {
    super.initState();
    // A live job changes on the worker's device, so poll while it is running.
    _poll = Timer.periodic(const Duration(seconds: 8), (_) {
      final job = ref.read(jobProvider(widget.jobId)).valueOrNull;
      if (job != null && _liveStatuses.contains(job.status)) {
        ref.invalidate(jobProvider(widget.jobId));
        if (job.status == 'bidding') ref.invalidate(bidsProvider(widget.jobId));
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Hands the number to the phone's dialler rather than placing the call:
  /// the person still chooses to press the green button.
  Future<void> _call(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (!await launchUrl(uri)) {
      if (!mounted) return;
      setState(() => _error = 'Could not open the dialler for $phone');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(jobProvider(widget.jobId));
      ref.invalidate(bidsProvider(widget.jobId));
      ref.invalidate(activeJobsProvider);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(langProvider);
    final async = ref.watch(jobProvider(widget.jobId));

    return Scaffold(
      appBar: AppBar(
        title: Text(async.valueOrNull?.task ?? ''),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.canPop() ? context.pop() : context.go('/jobs'),
        ),
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
          error: (e, __) => Padding(padding: const EdgeInsets.all(20), child: ErrorNote('$e')),
          data: (job) => _body(job, lang),
        ),
      ),
    );
  }

  Widget _body(Job job, Lang lang) {
    final c = context.kazi;
    final user = ref.watch(sessionProvider).user;
    final isCustomer = job.customerId == user?.id;
    final isAssignedWorker = job.worker?.userId == user?.id;
    // Whoever the other side is: the worker for a customer, and vice versa.
    final counterpartId = isCustomer ? job.worker?.userId : job.customerId;
    final counterpartName = (isCustomer
            ? (job.worker?.name ?? '')
            : job.customerName)
        .split(' ')
        .first;
    final display_ = statusDisplay(job.status, lang);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(jobProvider(widget.jobId));
        ref.invalidate(bidsProvider(widget.jobId));
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${job.service.name(lang == Lang.sw)} · ${job.address.line1}',
                  style: sans(13, weight: 600, color: c.ink2),
                ),
              ),
              KaziPill(display_.label, tone: display_.tone),
            ],
          ),
          const SizedBox(height: 16),

          if (_error != null) ErrorNote(_error!),

          if (job.status == 'matching' && isCustomer)
            DispatchStatus(job: job),

          if (job.status == 'bidding' && isCustomer) _bidding(job, lang),
          if (job.status == 'bidding' && !isCustomer) _workerBid(job, lang),
          if (trackedStatuses.contains(job.status) && job.worker != null)
            _tracking(job, lang, isAssignedWorker),
          if (job.status == 'payment_pending' && isCustomer) _payment(job, lang),
          if (job.status == 'paid') _rating(job, lang, isCustomer),

          const SizedBox(height: 20),
          KaziCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.jobDetails(lang), style: display(16, weight: 700, color: c.ink)),
                const SizedBox(height: 10),
                // Plain, not italic: this is the customer's own description of
                // the work, and italics made it read as an aside rather than
                // the substance of the card.
                Text(
                  job.description,
                  style: sans(14.5, color: c.ink, height: 1.55),
                ),
                const SizedBox(height: 16),

                // The money is what the reader is deciding on, so it leads and
                // gets the weight. The old card gave the reference — a lookup
                // code nobody reads twice — the same size as the budget.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _Fact(
                        label: job.agreedPrice != null
                            ? S.agreedPrice(lang)
                            : const TP('Budget', 'Bajeti')(lang),
                        value: job.agreedPrice != null
                            ? tsh(job.agreedPrice!)
                            : '${tsh(job.budgetMin)}–${amountOnly(job.budgetMax)}',
                        strong: true,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _Fact(
                        label: S.duration(lang),
                        value: job.estimatedDuration,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                Divider(height: 1, color: c.line),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      const TP('Reference', 'Kumbukumbu')(lang),
                      style: sans(12, weight: 600, color: c.ink3),
                    ),
                    const Spacer(),
                    Text(
                      job.reference,
                      style: sans(12.5, weight: 700, color: c.ink3)
                          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (isCustomer &&
              {'bidding', 'matching', 'worker_selected'}.contains(job.status)) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await ref
                            .read(apiProvider)
                            .cancelJob(job.id, 'Cancelled by the customer');
                      }),
              style: OutlinedButton.styleFrom(foregroundColor: c.danger),
              child: Text(S.cancelJob(lang)),
            ),
          ],

          // Reporting stays available for the whole life of the job — the
          // reason to report usually appears mid-job, not at the end.
          if (counterpartId != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => showReportSheet(
                context,
                subjectId: counterpartId,
                subjectName: counterpartName,
                jobId: job.id,
              ),
              child: Text(
                TP('Report $counterpartName', 'Ripoti $counterpartName')(lang),
                style: sans(13.5, weight: 700, color: c.ink3),
              ),
            ),
          ],
        ],
      ),
    );
  }


  // ------------------------------------------------------------------ bidding

  Widget _bidding(Job job, Lang lang) {
    final bids = ref.watch(bidsProvider(job.id));
    final matches = ref.watch(matchesProvider(job.id));
    final search = ref.watch(bidSearchProvider(job.id)).valueOrNull;

    // The map is the screen, not a decoration: it renders even with nobody on
    // it yet, because an empty map with the radar running says "searching"
    // while a collapsed map says nothing at all.
    final onMap = search?.candidates ?? matches.valueOrNull ?? const <Worker>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SearchingMap(
          home: LatLng(job.address.lat, job.address.lng),
          workers: onMap,
          searching: job.status == 'bidding',
          invited: search?.invited ?? 0,
          bidCount: search?.bids ?? 0,
          elapsedSeconds: search?.elapsedSeconds ?? 0,
          focusedWorkerId: _focusedWorker,
          onWorkerTap: (w) => setState(() => _focusedWorker = w.id),
          lang: lang,
        ),
        const SizedBox(height: 20),

        bids.when(
          loading: () => const LoadingBlock(),
          error: (e, __) => ErrorNote('$e'),
          data: (rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                rows.isEmpty
                    ? S.waitingForBids(lang)
                    : '${rows.length} ${const TP('bids received', 'bei zimefika')(lang)}',
              ),
              for (final b in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: BidCard(
                    bid: b,
                    busy: _busy,
                    onAccept: () => _run(
                      () async => ref.read(apiProvider).acceptBid(job.id, b.id),
                    ),
                    onCounter: (amount, note) => _run(
                      () async => ref
                          .read(apiProvider)
                          .counterBid(job.id, b.id, amount, note),
                    ),
                    onDecline: () => _run(
                      () async => ref.read(apiProvider).withdrawBid(job.id, b.id),
                    ),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 12),
        matches.when(
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
          data: (workers) => workers.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(S.availableNow(lang)),
                    for (final (i, w) in workers.take(5).indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _MatchCard(
                          worker: w,
                          focused: _focusedWorker == w.id,
                          // The list is ranked, so only the top match carries a
                          // filled action. Four identical solid buttons give the
                          // customer nothing to lead with.
                          best: i == 0,
                          busy: _busy,
                          onFocus: () => setState(() => _focusedWorker = w.id),
                          onHire: () => _run(
                            () async => ref.read(apiProvider).assign(job.id, w.id),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  /// The worker's side of a bidding job.
  ///
  /// Once they have bid, this becomes their half of the negotiation: the
  /// customer's counter-offer and a way to answer it. Showing the bid form
  /// again would be a dead end — the API rejects a second bid on the same job.
  Widget _workerBid(Job job, Lang lang) {
    final mine = ref.watch(bidsProvider(job.id)).valueOrNull ?? const <Bid>[];
    final bid = mine.isEmpty ? null : mine.first;

    if (bid == null || !bid.open) {
      return _BidForm(
        job: job,
        busy: _busy,
        onSubmit: (amount, duration, message) => _run(
          () async => ref.read(apiProvider).submitBid(
                job.id,
                amount: amount,
                duration: duration,
                message: message,
              ),
        ),
      );
    }

    return WorkerBidStatus(
      bid: bid,
      busy: _busy,
      onRevise: (amount, note) => _run(
        () async => ref.read(apiProvider).counterBid(job.id, bid.id, amount, note),
      ),
      onWithdraw: () => _run(
        () async => ref.read(apiProvider).withdrawBid(job.id, bid.id),
      ),
    );
  }

  // ----------------------------------------------------------------- tracking

  Widget _tracking(Job job, Lang lang, bool isAssignedWorker) {
    final c = context.kazi;

    // Re-read on a timer while someone is on their way, so the pin actually
    // moves. The worker's app publishes its position every fifteen seconds;
    // without this the customer would be looking at wherever they were when
    // the screen opened.
    final live = ref.watch(trackedJobProvider(job.id)).valueOrNull;
    final tracked = live ?? job;
    final worker = tracked.worker ?? job.worker!;
    final index = trackedStatuses.indexOf(tracked.status);
    final next = _nextAction[tracked.status];
    final onTheWay = tracked.status == 'worker_en_route';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KaziMap(
          home: LatLng(tracked.address.lat, tracked.address.lng),
          workers: [worker],
          focusedWorkerId: worker.id,
          route: [
            LatLng(worker.lat, worker.lng),
            LatLng(tracked.address.lat, tracked.address.lng),
          ],
        ),
        if (onTheWay) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.near_me_rounded, size: 15, color: c.brand),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  TP(
                    '${worker.name.split(' ').first} is on the way — this map '
                        'updates as they move.',
                    '${worker.name.split(' ').first} yuko njiani — ramani hii '
                        'inasasishwa anapotembea.',
                  )(lang),
                  style: sans(12.5, weight: 600, color: c.ink2, height: 1.4),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        KaziCard(
          child: Column(
            children: [
              Row(
                children: [
                  Avatar(worker.initials, tone: true, size: 54),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(worker.name, style: sans(16, weight: 700, color: c.ink)),
                        const SizedBox(height: 3),
                        Text(
                          '${worker.headline} · ★ ${worker.rating.toStringAsFixed(2)}',
                          style: sans(12.5, weight: 600, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    // Disabled rather than silently inert when there is no
                    // number yet: a button that looks live and does nothing is
                    // worse than one that plainly cannot be pressed.
                    child: FilledButton.icon(
                      onPressed: tracked.contactPhone == null
                          ? null
                          : () => _call(tracked.contactPhone!),
                      icon: const Icon(Icons.call_rounded, size: 18),
                      label: Text(S.call(lang)),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showJobChat(
                        context,
                        jobId: tracked.id,
                        withName: tracked.contactName ?? worker.name,
                      ),
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                      label: Text(S.chat(lang)),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              for (var i = 0; i < trackedStatuses.length; i++)
                _TimelineRow(
                  label: statusDisplay(trackedStatuses[i], lang).label,
                  done: i < index,
                  current: i == index,
                  last: i == trackedStatuses.length - 1,
                ),
              if (isAssignedWorker && next != null) ...[
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                            () async =>
                                ref.read(apiProvider).setStatus(job.id, next.$1),
                          ),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.ink,
                    foregroundColor: c.bg,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(next.$2(lang)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ payment

  Widget _payment(Job job, Lang lang) => _PaymentPanel(
        job: job,
        onPaid: () {
          ref.invalidate(jobProvider(job.id));
          ref.invalidate(activeJobsProvider);
        },
      );

  Widget _rating(Job job, Lang lang, bool isCustomer) =>
      _RatingPanel(job: job, isCustomer: isCustomer);
}

// --------------------------------------------------------------------- pieces

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.label,
    required this.done,
    required this.current,
    required this.last,
  });

  final String label;
  final bool done;
  final bool current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final reached = done || current;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: reached ? c.brand : c.line,
                  shape: BoxShape.circle,
                  border: current
                      ? Border.all(color: c.brandSoft, width: 4)
                      : null,
                ),
              ),
              if (!last)
                Expanded(
                  child: Container(width: 2, color: done ? c.brand : c.line),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                label,
                style: sans(
                  13.5,
                  weight: current ? 700 : 600,
                  color: reached ? c.ink : c.ink3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatchCard extends ConsumerWidget {
  const _MatchCard({
    required this.worker,
    required this.focused,
    required this.best,
    required this.busy,
    required this.onFocus,
    required this.onHire,
  });

  final Worker worker;
  final bool focused;

  /// Top of the ranked list. Only this card's action is filled.
  final bool best;
  final bool busy;
  final VoidCallback onFocus;
  final VoidCallback onHire;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    return KaziCard(
      active: focused,
      onTap: onFocus,
      child: Column(
        children: [
          Row(
            children: [
              Avatar(worker.initials, tone: focused || best),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            worker.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sans(14.5, weight: 700, color: c.ink),
                          ),
                        ),
                        if (worker.isVerified) ...[
                          const SizedBox(width: 6),
                          const VerifiedBadge(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        StarRow(worker.rating),
                        if (worker.distanceKm != null) ...[
                          Text(' · ', style: sans(12, color: c.ink3)),
                          Text(
                            '${worker.distanceKm!.toStringAsFixed(1)} km',
                            style: sans(12, weight: 600, color: c.ink2),
                          ),
                        ],
                        if (worker.etaMinutes != null) ...[
                          Text(' · ', style: sans(12, color: c.ink3)),
                          Text(
                            '${worker.etaMinutes} min',
                            style: sans(12, weight: 600, color: c.ink2),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Text(tsh(worker.quotedPrice ?? 0), style: sans(15, weight: 800, color: c.ink)),
            ],
          ),
          const SizedBox(height: 10),
          // Sized to their labels and grouped at one end. Two half-width slabs
          // outweighed the single line of information above them, and splitting
          // them to opposite edges left a dead gap between.
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => context.push('/workers/${worker.id}'),
                style: TextButton.styleFrom(
                  foregroundColor: c.ink,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.only(left: 10, right: 6),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                // The chevron carries the affordance: as plain grey text this
                // read as a caption rather than something to tap.
                child: Row(
                  children: [
                    Text(S.profile(lang), style: sans(14, weight: 700, color: c.ink2)),
                    Icon(Icons.chevron_right_rounded, size: 18, color: c.ink3),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (best)
                FilledButton(
                  onPressed: busy ? null : onHire,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(112, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    textStyle: sans(14.5, weight: 700),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(S.hire(lang)),
                )
              else
                OutlinedButton(
                  onPressed: busy ? null : onHire,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.brand,
                    side: BorderSide(color: c.brand, width: 1.4),
                    minimumSize: const Size(112, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    textStyle: sans(14.5, weight: 700),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(S.hire(lang)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BidForm extends ConsumerStatefulWidget {
  const _BidForm({required this.job, required this.busy, required this.onSubmit});

  final Job job;
  final bool busy;
  final void Function(int amount, String duration, String message) onSubmit;

  @override
  ConsumerState<_BidForm> createState() => _BidFormState();
}

class _BidFormState extends ConsumerState<_BidForm> {
  late final _amount = TextEditingController(text: '${widget.job.budgetMin}');
  late final _duration = TextEditingController(text: widget.job.estimatedDuration);
  final _message = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _duration.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    return KaziCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.placeBid(lang), style: display(16, weight: 700, color: c.ink)),
          const SizedBox(height: 12),
          Text(S.yourPrice(lang), style: sans(13, weight: 700, color: c.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            style: sans(15, color: c.ink),
          ),
          const SizedBox(height: 12),
          Text(S.duration(lang), style: sans(13, weight: 700, color: c.ink)),
          const SizedBox(height: 8),
          TextField(controller: _duration, style: sans(15, color: c.ink)),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            maxLines: 3,
            style: sans(15, color: c.ink, height: 1.5),
            decoration: InputDecoration(hintText: S.bidMessage(lang)),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: widget.busy || _message.text.trim().isEmpty
                ? null
                : () => widget.onSubmit(
                      int.tryParse(_amount.text) ?? 0,
                      _duration.text.trim(),
                      _message.text.trim(),
                    ),
            child: Text(S.submitBid(lang)),
          ),
        ],
      ),
    );
  }
}

class _PaymentPanel extends ConsumerStatefulWidget {
  const _PaymentPanel({required this.job, required this.onPaid});
  final Job job;
  final VoidCallback onPaid;

  @override
  ConsumerState<_PaymentPanel> createState() => _PaymentPanelState();
}

class _PaymentPanelState extends ConsumerState<_PaymentPanel> {
  String? _methodId;
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final methods = ref.watch(paymentMethodsProvider);

    final amount = widget.job.agreedPrice ?? widget.job.budgetMax;
    final fee = platformFee(amount);
    final total = amount + fee;

    _methodId ??= methods.valueOrNull
        ?.where((m) => m.isDefault)
        .firstOrNull
        ?.id ??
        methods.valueOrNull?.firstOrNull?.id;

    return KaziCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.payTitle(lang), style: display(17, weight: 700, color: c.ink)),
          const SizedBox(height: 14),
          _line(S.jobPrice(lang), tsh(amount)),
          _line(S.platformFeeLabel(lang), tsh(fee)),
          const Divider(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: Text(S.total(lang), style: sans(15, weight: 700, color: c.ink))),
              Text(tsh(total), style: display(25, weight: 800, color: c.brand, height: 1)),
            ],
          ),
          const SizedBox(height: 20),
          Text(S.paymentMethod(lang), style: sans(14, weight: 700, color: c.ink)),
          const SizedBox(height: 10),
          methods.when(
            loading: () => const LoadingBlock(height: 60),
            error: (e, __) => ErrorNote('$e'),
            data: (rows) => rows.isEmpty
                ? ErrorNote(S.noPaymentMethod(lang))
                : Column(
                    children: [
                      for (final m in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: KaziCard(
                            active: _methodId == m.id,
                            onTap: () => setState(() => _methodId = m.id),
                            padding: const EdgeInsets.all(13),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(m.label, style: sans(14, weight: 700, color: c.ink)),
                                      const SizedBox(height: 2),
                                      Text(
                                        m.maskedRef,
                                        style: sans(11.5, weight: 600, color: c.ink3),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  _methodId == m.id
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: _methodId == m.id ? c.brand : c.line,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          if (_error != null) ErrorNote(_error!),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy || _methodId == null
                ? null
                : () async {
                    setState(() {
                      _busy = true;
                      _error = null;
                    });
                    try {
                      final payment = await ref
                          .read(apiProvider)
                          .pay(widget.job.id, _methodId!);
                      if (payment.status == 'failed') {
                        setState(() => _error = payment.failureReason ?? 'Payment declined');
                        return;
                      }
                      widget.onPaid();
                    } on ApiException catch (e) {
                      setState(() => _error = e.message);
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: Text(_busy ? S.processing(lang) : '${S.pay(lang)} ${tsh(total)}'),
          ),
          const SizedBox(height: 10),
          Text(
            S.escrowNote(lang),
            textAlign: TextAlign.center,
            style: sans(12, color: c.ink3, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _line(String label, String value) {
    final c = context.kazi;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(child: Text(label, style: sans(13.5, weight: 600, color: c.ink2))),
          Text(value, style: sans(14, weight: 700, color: c.ink)),
        ],
      ),
    );
  }
}

class _RatingPanel extends ConsumerStatefulWidget {
  const _RatingPanel({required this.job, required this.isCustomer});
  final Job job;
  final bool isCustomer;

  @override
  ConsumerState<_RatingPanel> createState() => _RatingPanelState();
}

class _RatingPanelState extends ConsumerState<_RatingPanel> {
  static const _dimensions = [
    ('quality', TP('Quality of work', 'Ubora wa kazi')),
    ('professionalism', TP('Professionalism', 'Uadilifu')),
    ('punctuality', TP('Punctuality', 'Kuwa kwa wakati')),
    ('communication', TP('Communication', 'Mawasiliano')),
    ('value', TP('Value for money', 'Thamani ya pesa')),
  ];

  int _rating = 0;
  final Map<String, int> _dims = {};
  final _comment = TextEditingController();
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    if (_done) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.successSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.success),
        ),
        child: Text(S.reviewPublished(lang), style: sans(14, weight: 700, color: c.success)),
      );
    }

    final subject = widget.isCustomer
        ? widget.job.worker?.name ?? ''
        : widget.job.customerName;

    return KaziCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${const TP('How did', 'Alifanyaje')(lang)} ${subject.split(' ').first}?',
            style: display(18, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var n = 1; n <= 5; n++)
                IconButton(
                  onPressed: () => setState(() => _rating = n),
                  icon: Icon(
                    Icons.star_rounded,
                    size: 34,
                    color: n <= _rating ? c.accent : c.line,
                  ),
                ),
            ],
          ),
          Text(
            S.ratingWords[_rating](lang),
            style: sans(14, weight: 700, color: c.brand),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (final (key, label) in _dimensions)
                  Row(
                    children: [
                      Expanded(
                        child: Text(label(lang), style: sans(13.5, weight: 600, color: c.ink)),
                      ),
                      for (var n = 1; n <= 5; n++)
                        GestureDetector(
                          onTap: () => setState(() => _dims[key] = n),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.star_rounded,
                              size: 18,
                              color: n <= (_dims[key] ?? 0) ? c.accent : c.line,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _comment,
            maxLines: 3,
            style: sans(14, color: c.ink, height: 1.5),
            decoration: InputDecoration(hintText: S.commentHint(lang)),
          ),
          if (_error != null) ErrorNote(_error!),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy || _rating == 0
                ? null
                : () async {
                    setState(() {
                      _busy = true;
                      _error = null;
                    });
                    try {
                      await ref.read(apiProvider).review(widget.job.id, {
                        'rating': _rating,
                        ..._dims,
                        if (_comment.text.trim().isNotEmpty)
                          'comment': _comment.text.trim(),
                      });
                      setState(() => _done = true);
                    } on ApiException catch (e) {
                      setState(() => _error = e.message);
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: Text(S.submitRating(lang)),
          ),
        ],
      ),
    );
  }
}

/// One labelled number in the job card. Two of these side by side read faster
/// than four stacked label/value rows, and let the money carry more weight
/// than the duration beside it.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: sans(11.5, weight: 700, color: c.ink3).copyWith(letterSpacing: 0.4),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: strong
              ? display(19, weight: 700, color: c.ink)
              : sans(15, weight: 700, color: c.ink),
        ),
      ],
    );
  }
}
