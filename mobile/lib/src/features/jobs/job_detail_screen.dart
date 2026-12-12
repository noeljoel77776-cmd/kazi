import '../../core/lifecycle.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/kazi_map.dart';
import '../../widgets/mobile_money.dart';
import '../../widgets/report_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bid_card.dart';
import 'cancel_sheet.dart';
import 'navigate_sheet.dart';
import 'sos_sheet.dart';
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
      // Hidden, or the live socket is up and will say when it changes.
      if (!appForeground.value || realtimeLive.value) return;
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
      setState(
        () => _error = TP(
          'Could not open the dialler for $phone',
          'Imeshindwa kufungua simu kupiga $phone',
        )(ref.read(langProvider)),
      );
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

    // A new offer on the customer's own job announces itself: a tap and a
    // line saying who and how much, the moment it lands.
    ref.listen(bidsProvider(widget.jobId), (before, next) {
      final job = ref.read(jobProvider(widget.jobId)).valueOrNull;
      final me = ref.read(sessionProvider).user?.id;
      if (job == null || job.customerId != me || before?.valueOrNull == null) {
        return;
      }
      final known = before!.valueOrNull!.map((b) => b.id).toSet();
      final fresh = (next.valueOrNull ?? const <Bid>[]).where(
        (b) => !known.contains(b.id),
      );
      for (final b in fresh) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              TP(
                'New offer from ${b.workerName.split(' ').first}: ${tsh(b.amount)}',
                'Bei mpya kutoka kwa ${b.workerName.split(' ').first}: ${tsh(b.amount)}',
              )(lang),
            ),
          ),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(async.valueOrNull?.task ?? ''),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/jobs'),
        ),
        actions: [
          // While someone is on their way or working: one tap from help.
          if (async.valueOrNull case final j?
              when const {
                    'worker_selected',
                    'worker_en_route',
                    'arrived',
                    'in_progress',
                  }.contains(j.status) &&
                  (j.customerId == ref.watch(sessionProvider).user?.id ||
                      j.worker?.userId == ref.watch(sessionProvider).user?.id))
            SosButton(jobId: j.id),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () =>
              const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
          error: (e, __) => e is ApiException && e.statusCode == 403
              ? const _NotAvailable()
              : Padding(
                  padding: const EdgeInsets.all(20),
                  child: ErrorNote('$e'),
                ),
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
    final counterpartName =
        (isCustomer ? (job.worker?.name ?? '') : job.customerName)
            .split(' ')
            .first;
    final negotiating =
        (ref.watch(bidsProvider(job.id)).valueOrNull ?? const <Bid>[]).any(
          (b) => b.workerUserId == user?.id && b.open,
        );
    final display_ = job.late
        ? (
            label: const TP('Running late', 'Amechelewa')(lang),
            tone: PillTone.danger,
          )
        : statusDisplay(job.status, lang, asWorker: isAssignedWorker);

    return RefreshIndicator.adaptive(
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

          if (job.status == 'matching' && isCustomer) DispatchStatus(job: job),

          if (job.status == 'bidding' && isCustomer) _bidding(job, lang),
          // Once they have a price on the table the negotiation is their next
          // move, so it leads; before that, they read the job first.
          if (job.status == 'bidding' && !isCustomer && negotiating) ...[
            _workerBid(job, lang),
            const SizedBox(height: 16),
          ],
          if (trackedStatuses.contains(job.status) && job.worker != null)
            _tracking(job, lang, isAssignedWorker),
          if (job.status == 'payment_pending' && isCustomer)
            _payment(job, lang),
          // Rating opens as soon as the work is done, not only after paying:
          // the customer is still looking at the result, which is when they
          // know how it went.
          if ({'payment_pending', 'paid'}.contains(job.status) &&
              job.worker != null &&
              (isCustomer || isAssignedWorker)) ...[
            const SizedBox(height: 16),
            _rating(job, lang, isCustomer),
          ],

          const SizedBox(height: 20),
          KaziCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.jobDetails(lang),
                  style: display(16, weight: 700, color: c.ink),
                ),
                const SizedBox(height: 10),
                // Plain, not italic: this is the customer's own description of
                // the work, and italics made it read as an aside rather than
                // the substance of the card.
                Text(
                  job.description,
                  style: sans(14.5, color: c.ink, height: 1.55),
                ),
                if (job.photos.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _JobPhotos(job.photos),
                ],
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
                      style: sans(12.5, weight: 700, color: c.ink3).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // A worker deciding whether to bid reads the job first, then sees
          // where it is, and only then names a price.
          if (job.status == 'bidding' && !isCustomer && !negotiating) ...[
            const SizedBox(height: 16),
            _JobLocation(job: job),
            const SizedBox(height: 16),
            _workerBid(job, lang),
          ],

          if (job.status == 'cancelled' && job.cancelReason != null) ...[
            const SizedBox(height: 12),
            _CancelledNote(job: job, isCustomer: isCustomer, lang: lang),
          ],

          // Either side can call it off before work starts — with a reason
          // from the list, which the other person is shown.
          if ((isCustomer &&
                  {
                    'requested',
                    'bidding',
                    'matching',
                    'worker_selected',
                    'worker_en_route',
                    'arrived',
                  }.contains(job.status)) ||
              (isAssignedWorker &&
                  {
                    'worker_selected',
                    'worker_en_route',
                    'arrived',
                  }.contains(job.status))) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('cancel-job'),
              onPressed: _busy
                  ? null
                  : () async {
                      final done = await showCancelSheet(context, ref, job.id);
                      if (done) {
                        ref
                          ..invalidate(jobProvider(job.id))
                          ..invalidate(activeJobsProvider)
                          ..invalidate(workerJobsProvider);
                      }
                    },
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
                aboutCustomer: !isCustomer,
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
              // With no bids the line under the map already says so; an empty
              // heading here just stacked onto the next one.
              if (rows.isNotEmpty)
                SectionHeader(
                  '${rows.length} ${rows.length == 1 ? const TP('bid received', 'bei imefika')(lang) : const TP('bids received', 'bei zimefika')(lang)}',
                ),
              for (final b in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: BidCard(
                    bid: b,
                    busy: _busy,
                    onAccept: () => _run(() async {
                      await ref.read(apiProvider).acceptBid(job.id, b.id);
                      // Hired: the decision of the whole screen just landed.
                      HapticFeedback.mediumImpact();
                    }),
                    onCounter: (amount, note) => _run(
                      () async => ref
                          .read(apiProvider)
                          .counterBid(job.id, b.id, amount, note),
                    ),
                    onDecline: () => _run(
                      () async =>
                          ref.read(apiProvider).withdrawBid(job.id, b.id),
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
                            () async =>
                                ref.read(apiProvider).assign(job.id, w.id),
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
          () async => ref
              .read(apiProvider)
              .submitBid(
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
        () async =>
            ref.read(apiProvider).counterBid(job.id, bid.id, amount, note),
      ),
      onWithdraw: () =>
          _run(() async => ref.read(apiProvider).withdrawBid(job.id, bid.id)),
      onAccept: () => _run(() async {
        await ref.read(apiProvider).acceptBid(job.id, bid.id);
        // Booked: the board, their bids and their own status all change.
        ref
          ..invalidate(workerJobsProvider)
          ..invalidate(myBidsProvider)
          ..invalidate(openJobsProvider)
          ..invalidate(myWorkerProfileProvider);
      }),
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
    final me = ref.watch(sessionProvider).user?.id;
    final unread =
        (ref.watch(unreadMessagesProvider(job.id)).valueOrNull ??
                const <JobMessage>[])
            .where((m) => m.senderId != me && m.readAt == null)
            .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KaziMap(
          home: LatLng(tracked.address.lat, tracked.address.lng),
          workers: [worker],
          // The worker's own position needs no tag; for the customer, the
          // tag says who is coming rather than a price already agreed.
          workersAsDots: isAssignedWorker,
          tagWithName: true,
          focusedWorkerId: worker.id,
          route: [
            LatLng(worker.lat, worker.lng),
            LatLng(tracked.address.lat, tracked.address.lng),
          ],
        ),
        // Running late: said plainly, with what happens next, to both sides.
        if (tracked.late && tracked.arriveBy != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('late-notice'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.dangerSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: c.danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAssignedWorker
                        ? TP(
                            "You're past your arrive-by time (${timeOfDay(tracked.arriveBy!.toLocal())}). Get there soon or message the customer — if you don't arrive, the job goes to another worker.",
                            'Umepita muda wa kufika (${timeOfDay(tracked.arriveBy!.toLocal())}). Fika haraka au mwandikie mteja — usipofika, kazi itapewa mfanyakazi mwingine.',
                          )(lang)
                        : TP(
                            '${worker.name.split(' ').first} was due at ${timeOfDay(tracked.arriveBy!.toLocal())}. If they still don\'t arrive soon, we\'ll automatically find another worker nearby.',
                            '${worker.name.split(' ').first} alitakiwa kufika ${timeOfDay(tracked.arriveBy!.toLocal())}. Asipofika hivi karibuni, tutatafuta mfanyakazi mwingine wa karibu.',
                          )(lang),
                    style: sans(13, weight: 600, color: c.ink, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        ] else if (tracked.arriveBy != null && !onTheWay) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 15, color: c.brand),
              const SizedBox(width: 7),
              Text(
                TP(
                  'Arrives by ${timeOfDay(tracked.arriveBy!.toLocal())}',
                  'Atafika kabla ya ${timeOfDay(tracked.arriveBy!.toLocal())}',
                )(lang),
                style: sans(12.5, weight: 700, color: c.ink2),
              ),
            ],
          ),
        ],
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
                  // The other side of the job: the worker sees who they are
                  // going to, the customer sees who is coming. Showing the
                  // worker their own card offered to call themselves.
                  if (isAssignedWorker)
                    Avatar(
                      _initialsOf(tracked.contactName ?? job.customerName),
                      tone: true,
                      size: 54,
                    )
                  else
                    Avatar(
                      worker.initials,
                      imageUrl: worker.avatarUrl == null
                          ? null
                          : ref.read(apiProvider).mediaUrl(worker.avatarUrl!),
                      tone: true,
                      size: 54,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAssignedWorker
                              ? (tracked.contactName ?? job.customerName)
                              : worker.name,
                          style: sans(16, weight: 700, color: c.ink),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isAssignedWorker
                              ? '${const TP('Customer', 'Mteja')(lang)} · ${tracked.address.line1}'
                              : '${worker.headline} · ★ ${worker.rating.toStringAsFixed(2)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('job-chat'),
                      onPressed: () => showJobChat(
                        context,
                        jobId: tracked.id,
                        withName:
                            tracked.contactName ??
                            (isAssignedWorker ? job.customerName : worker.name),
                        phone: tracked.contactPhone,
                        status: tracked.status,
                        task: tracked.task,
                        asWorker: isAssignedWorker,
                      ),
                      // A count of what they have not read yet, so a message
                      // never waits unseen behind a closed chat.
                      icon: Badge(
                        isLabelVisible: unread > 0,
                        label: Text('$unread'),
                        child: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 18,
                        ),
                      ),
                      label: Text(S.chat(lang)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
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
                      : () => _run(() async {
                          // Arriving and starting happen at the job: the
                          // phone says where it is and the server checks.
                          Coords? here;
                          if (const {
                            'arrived',
                            'in_progress',
                          }.contains(next.$1)) {
                            final fix = await preciseFix();
                            here = fix.coords;
                            if (here == null) {
                              throw ApiException(
                                0,
                                const TP(
                                  'Turn on location so KAZI can confirm you are at the job.',
                                  'Washa eneo ili KAZI ithibitishe uko kwenye kazi.',
                                )(lang),
                              );
                            }
                          }
                          await ref
                              .read(apiProvider)
                              .setStatus(
                                job.id,
                                next.$1,
                                lat: here?.lat,
                                lng: here?.lng,
                              );
                          HapticFeedback.mediumImpact();
                          // Starting the trip is starting to drive: the
                          // customer has just been told, so open the way.
                          if (next.$1 == 'worker_en_route' && mounted) {
                            await showNavigateSheet(
                              context,
                              tracked.address,
                              lang,
                            );
                          }
                        }),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.ink,
                    foregroundColor: c.bg,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(next.$2(lang)),
                ),
              ],
              if (isAssignedWorker &&
                  const {
                    'worker_selected',
                    'worker_en_route',
                  }.contains(tracked.status)) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('job-directions'),
                  onPressed: () =>
                      showNavigateSheet(context, tracked.address, lang),
                  icon: const Icon(Icons.near_me_rounded, size: 20),
                  label: Text(
                    const TP(
                      'Navigate or get a ride',
                      'Elekezwa au pata usafiri',
                    )(lang),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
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
      // What they owe and what they have spent changed with this payment.
      ref
        ..invalidate(spendingProvider)
        ..invalidate(jobHistoryProvider);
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
              Avatar(
                worker.initials,
                imageUrl: worker.avatarUrl == null
                    ? null
                    : ref.read(apiProvider).mediaUrl(worker.avatarUrl!),
                tone: focused || best,
              ),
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
              Text(
                tsh(worker.quotedPrice ?? 0),
                style: sans(15, weight: 800, color: c.ink),
              ),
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
                    Text(
                      S.profile(lang),
                      style: sans(14, weight: 700, color: c.ink2),
                    ),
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
  const _BidForm({
    required this.job,
    required this.busy,
    required this.onSubmit,
  });

  final Job job;
  final bool busy;
  final void Function(int amount, String duration, String message) onSubmit;

  @override
  ConsumerState<_BidForm> createState() => _BidFormState();
}

class _BidFormState extends ConsumerState<_BidForm> {
  late final _amount = TextEditingController(text: '${widget.job.budgetMin}');
  late final _duration = TextEditingController(
    text: widget.job.estimatedDuration,
  );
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
            style: sans(15, weight: 700, color: c.ink),
            decoration: InputDecoration(
              prefixText: 'TSh  ',
              prefixStyle: sans(15, weight: 700, color: c.ink3),
              helperText: TP(
                'Their budget: ${tsh(widget.job.budgetMin)}–${amountOnly(widget.job.budgetMax)}',
                'Bajeti yao: ${tsh(widget.job.budgetMin)}–${amountOnly(widget.job.budgetMax)}',
              )(lang),
            ),
          ),
          const SizedBox(height: 12),
          Text(S.duration(lang), style: sans(13, weight: 700, color: c.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: _duration,
            style: sans(15, color: c.ink),
          ),
          const SizedBox(height: 12),
          // Labelled like the fields above, and saying it is required: the
          // button stayed grey with no hint of what it was waiting for.
          Text(
            const TP('Message to the customer', 'Ujumbe kwa mteja')(lang),
            style: sans(13, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _message,
            maxLines: 3,
            style: sans(15, color: c.ink, height: 1.5),
            decoration: InputDecoration(
              hintText: S.bidMessage(lang),
              helperText: _message.text.trim().isEmpty
                  ? const TP(
                      'Required — say how you would do it.',
                      'Lazima — eleza utakavyofanya.',
                    )(lang)
                  : null,
            ),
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

    // The server's figures: the fee is zero for a customer on KAZI Plus.
    final quote = ref.watch(paymentQuoteProvider(widget.job.id)).valueOrNull;
    final amount = quote?.amount ?? widget.job.agreedPrice ?? widget.job.budgetMax;
    final fee = quote?.platformFee ?? platformFee(amount);
    final total = quote?.total ?? amount + fee;

    _methodId ??=
        methods.valueOrNull?.where((m) => m.isDefault).firstOrNull?.id ??
        methods.valueOrNull?.firstOrNull?.id;

    return KaziCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.payTitle(lang), style: display(17, weight: 700, color: c.ink)),
          const SizedBox(height: 14),
          _line(S.jobPrice(lang), tsh(amount)),
          _line(
            quote?.plan != null
                ? '${S.platformFeeLabel(lang)} · ${quote!.plan}'
                : S.platformFeeLabel(lang),
            fee == 0 ? const TP('Free', 'Bure')(lang) : tsh(fee),
          ),
          const Divider(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  S.total(lang),
                  style: sans(15, weight: 700, color: c.ink),
                ),
              ),
              Text(
                tsh(total),
                style: display(25, weight: 800, color: c.brand, height: 1),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            S.paymentMethod(lang),
            style: sans(14, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 10),
          methods.when(
            loading: () => const LoadingBlock(height: 60),
            error: (e, __) => ErrorNote('$e'),
            data: (rows) => rows.isEmpty
                // Not a dead end: the number can be added right here.
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        S.noPaymentMethod(lang),
                        style: sans(
                          13.5,
                          color: context.kazi.ink2,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('pay-add-momo'),
                        onPressed: () => showAddMobileMoney(context),
                        icon: const Icon(Icons.add_rounded),
                        label: Text(
                          const TP('Add mobile money', 'Ongeza pesa ya simu')(
                            lang,
                          ),
                        ),
                      ),
                    ],
                  )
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        m.label,
                                        style: sans(
                                          14,
                                          weight: 700,
                                          color: c.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        m.maskedRef,
                                        style: sans(
                                          11.5,
                                          weight: 600,
                                          color: c.ink3,
                                        ),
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
                        setState(
                          () => _error =
                              payment.failureReason ??
                              const TP(
                                'Payment declined',
                                'Malipo yamekataliwa',
                              )(ref.read(langProvider)),
                        );
                        return;
                      }
                      widget.onPaid();
                    } on ApiException catch (e) {
                      setState(() => _error = e.message);
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: Text(
              _busy ? S.processing(lang) : '${S.pay(lang)} ${tsh(total)}',
            ),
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
          Expanded(
            child: Text(label, style: sans(13.5, weight: 600, color: c.ink2)),
          ),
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

    // Already rated: their stars, not a form the server would refuse.
    final given = widget.job.myRating;
    if (given != null && !_done) {
      final subject = widget.isCustomer
          ? widget.job.worker?.name ?? ''
          : widget.job.customerName;
      return KaziCard(
        key: const Key('rated'),
        child: Row(
          children: [
            Expanded(
              child: Text(
                TP(
                  'You rated ${subject.split(' ').first}',
                  'Ulimpa ${subject.split(' ').first}',
                )(lang),
                style: sans(14.5, weight: 700, color: c.ink),
              ),
            ),
            for (var n = 1; n <= 5; n++)
              Icon(
                n <= given ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 20,
                color: c.accent,
              ),
          ],
        ),
      );
    }

    if (_done) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.successSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.success),
        ),
        child: Text(
          S.reviewPublished(lang),
          style: sans(14, weight: 700, color: c.success),
        ),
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
                        child: Text(
                          label(lang),
                          style: sans(13.5, weight: 600, color: c.ink),
                        ),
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
                      ref.invalidate(jobProvider(widget.job.id));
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
          style: sans(
            11.5,
            weight: 700,
            color: c.ink3,
          ).copyWith(letterSpacing: 0.4),
        ),
        const SizedBox(height: 4),
        // One line, shrinking if it must: a range broken after its dash
        // ("TSh 20,000–" / "35,000") reads as two numbers.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: strong
                ? display(19, weight: 700, color: c.ink)
                : sans(15, weight: 700, color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// The photos the customer attached, shown to everyone who can see the job.
///
/// A worker deciding whether to bid needs to look at the leak before quoting
/// for it, so these are not held back for the assigned worker. Tapping one
/// opens it full-screen: a thumbnail is not enough to judge a job by.
class _JobPhotos extends ConsumerWidget {
  const _JobPhotos(this.photos);

  final List<Media> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final api = ref.watch(apiProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          S.photosLabel(lang).toUpperCase(),
          style: sans(10.5, weight: 800, color: c.ink3, height: 1.2),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 100,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: photos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final url = api.mediaUrl(photos[i].url);
              return GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _PhotoViewer(url),
                    fullscreenDialog: true,
                  ),
                ),
                child: Container(
                  width: 100,
                  height: 100,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: c.surface2,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.line),
                  ),
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.broken_image_outlined, color: c.ink3),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One photo, full screen, pinch to zoom.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer(this.url);

  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(
              Icons.broken_image_outlined,
              color: Colors.white54,
              size: 48,
            ),
          ),
        ),
      ),
    );
  }
}

String _initialsOf(String name) {
  final parts = name.split(' ').where((p) => p.isNotEmpty).take(2);
  final out = parts.map((p) => p[0].toUpperCase()).join();
  return out.isEmpty ? '?' : out;
}

/// Where the job is and how far from the worker: what decides whether it is
/// worth bidding on, so it sits between the description and the price.
class _JobLocation extends ConsumerWidget {
  const _JobLocation({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final here = ref.watch(customerLocationProvider).valueOrNull;
    final at = LatLng(job.address.lat, job.address.lng);
    final km = here == null
        ? job.distanceKm
        : Geolocator.distanceBetween(
                here.coords.lat,
                here.coords.lng,
                at.latitude,
                at.longitude,
              ) /
              1000;

    return KaziCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KaziMap(home: at, height: 170),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Icon(Icons.place_rounded, size: 18, color: c.brand),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    job.address.line1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(14, weight: 700, color: c.ink),
                  ),
                ),
                if (km != null)
                  Text(
                    TP(
                      '${km.toStringAsFixed(1)} km away',
                      'km ${km.toStringAsFixed(1)}',
                    )(lang),
                    style: sans(13, weight: 800, color: c.brand),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A job this person may not open — another trade, outside their area, or
/// already someone else's. Said plainly, with a way back, instead of a bare
/// "Not your job" in red.
class _NotAvailable extends ConsumerWidget {
  const _NotAvailable();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.lock_outline_rounded, color: c.ink2, size: 26),
          ),
          const SizedBox(height: 18),
          Text(
            const TP(
              "This job isn't available to you",
              'Kazi hii haipatikani kwako',
            )(lang),
            style: display(24, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 8),
          Text(
            const TP(
              'You can only see jobs in your skills and area, or ones given to you. This one may also have been taken.',
              'Unaona kazi za ujuzi na eneo lako tu, au ulizopewa. Huenda hii pia imeshachukuliwa.',
            )(lang),
            style: sans(14.5, color: c.ink2, height: 1.5),
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(const TP('Back to jobs', 'Rudi kwenye kazi')(lang)),
          ),
        ],
      ),
    );
  }
}

/// Who called the job off and why, on a cancelled job.
class _CancelledNote extends StatelessWidget {
  const _CancelledNote({
    required this.job,
    required this.isCustomer,
    required this.lang,
  });

  final Job job;
  final bool isCustomer;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final mine =
        (job.cancelledBy == 'customer' && isCustomer) ||
        (job.cancelledBy == 'worker' && !isCustomer);
    final who = switch (job.cancelledBy) {
      _ when mine => const TP('You cancelled', 'Uliisitisha'),
      'customer' => const TP('The customer cancelled', 'Mteja aliisitisha'),
      'worker' => const TP('The worker cancelled', 'Fundi aliisitisha'),
      'staff' => const TP(
        'KAZI cancelled this job',
        'KAZI iliisitisha kazi hii',
      ),
      _ => const TP('Cancelled', 'Imesitishwa'),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(color: c.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cancel_outlined, color: c.danger, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(who(lang), style: sans(14.5, weight: 800, color: c.ink)),
                const SizedBox(height: 2),
                Text(
                  job.cancelReason!,
                  style: sans(13.5, color: c.ink2, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
