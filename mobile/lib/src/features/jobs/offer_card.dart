import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// An incoming job, offered to this worker for a short window.
///
/// The countdown runs locally from `secondsRemaining` so it moves every second
/// without a request per tick; the provider re-polls for the truth. Declining
/// hands the job to the next nearby worker immediately rather than waiting for
/// the window to run out.
class OfferCard extends ConsumerStatefulWidget {
  const OfferCard({
    super.key,
    required this.offer,
    this.onResolved,
    this.onAccepted,
  });

  final Offer offer;
  final VoidCallback? onResolved;

  /// Where to go once accepted. Defaults to pushing the job screen; a card
  /// shown in a sheet closes the sheet first instead.
  final ValueChanged<String>? onAccepted;

  @override
  ConsumerState<OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends ConsumerState<OfferCard> {
  Timer? _tick;
  late int _left = widget.offer.secondsRemaining;
  bool _busy = false;
  String? _error;

  /// Why they are saying no to a hire request; the customer is told.
  String? _reason;
  bool _declining = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final warnAt = widget.offer.direct ? 60 : 10;
      // One tap as the strip turns red — the only moment the countdown needs
      // the worker's attention. Not a tick per second.
      if (_left == warnAt + 1) HapticFeedback.lightImpact();
      setState(() => _left = _left > 0 ? _left - 1 : 0);
    });
  }

  @override
  void didUpdateWidget(covariant OfferCard old) {
    super.didUpdateWidget(old);
    if (old.offer.secondsRemaining != widget.offer.secondsRemaining) {
      _left = widget.offer.secondsRemaining;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _respond({required bool accept}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      if (accept) {
        await api.acceptOffer(widget.offer.jobId);
        // A commitment just landed: the job is theirs.
        HapticFeedback.mediumImpact();
        ref.invalidate(workerJobsProvider);
        if (mounted) {
          final go = widget.onAccepted;
          go != null
              ? go(widget.offer.jobId)
              : context.push('/jobs/${widget.offer.jobId}');
        }
      } else {
        await api.declineOffer(widget.offer.jobId, reason: _reason);
      }
      ref.invalidate(openJobsProvider);
      widget.onResolved?.call();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final o = widget.offer;
    final expiring = _left <= (o.direct ? 60 : 10);
    final tone = expiring ? c.danger : c.brand;
    final takeHome = (o.quotedPrice * (1 - _feeRate)).round();
    final title = o.direct
        ? TP(
            'Hire request from ${o.customerName ?? 'a customer'}',
            'Ombi la kazi kutoka kwa ${o.customerName ?? 'mteja'}',
          )(lang)
        : const TP('New job for you', 'Kazi mpya kwako')(lang);

    return KaziCard(
      key: Key(o.direct ? 'hire-request' : 'job-offer'),
      active: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Countdown strip: the one thing that matters here is time left.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: expiring ? c.dangerSoft : c.brandSoft,
            child: Row(
              children: [
                Icon(
                  o.direct ? Icons.person_pin_rounded : Icons.bolt_rounded,
                  size: 17,
                  color: tone,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(12.5, weight: 800, color: tone),
                  ),
                ),
                Text(_clock(_left), style: sans(13, weight: 800, color: tone)),
              ],
            ),
          ),
          ClipRRect(
            child: LinearProgressIndicator(
              value: (_left / (o.windowSeconds <= 0 ? 45 : o.windowSeconds))
                  .clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: c.surface2,
              valueColor: AlwaysStoppedAnimation(tone),
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (o.task != null || o.serviceName != null) ...[
                  Text(
                    o.task ?? o.serviceName!,
                    style: sans(16, weight: 800, color: c.ink),
                  ),
                  if (o.task != null && o.serviceName != null)
                    Text(
                      o.serviceName!,
                      style: sans(12.5, weight: 600, color: c.ink3),
                    ),
                  const SizedBox(height: 12),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tsh(takeHome),
                            style: display(28, weight: 800, color: c.ink),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            TP(
                              'you take home · ${tsh(o.quotedPrice)} job price',
                              'unachopata · bei ya kazi ${tsh(o.quotedPrice)}',
                            )(lang),
                            style: sans(12.5, weight: 600, color: c.ink3),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _Fact(
                          icon: Icons.location_on_outlined,
                          text: '${o.distanceKm.toStringAsFixed(1)} km',
                        ),
                        const SizedBox(height: 6),
                        _Fact(
                          icon: Icons.schedule_rounded,
                          text:
                              '${o.etaMinutes} '
                              '${const TP('min away', 'dk mbali')(lang)}',
                        ),
                      ],
                    ),
                  ],
                ),

                if (o.description != null &&
                    o.description!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    o.description!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: sans(13.5, color: c.ink2, height: 1.45),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    if (o.area != null)
                      _Fact(icon: Icons.place_outlined, text: o.area!),
                    _Fact(
                      icon: Icons.event_outlined,
                      text: o.scheduledFor == null
                          ? const TP(
                              'As soon as possible',
                              'Haraka iwezekanavyo',
                            )(lang)
                          : '${shortDate(o.scheduledFor!.toLocal())}, ${timeOfDay(o.scheduledFor!.toLocal())}',
                    ),
                    if (o.estimatedDuration != null)
                      _Fact(
                        icon: Icons.timelapse_rounded,
                        text: o.estimatedDuration!,
                      ),
                    if (o.photoCount > 0)
                      _Fact(
                        icon: Icons.photo_outlined,
                        text: TP(
                          '${o.photoCount} photos',
                          'picha ${o.photoCount}',
                        )(lang),
                      ),
                  ],
                ),
                if (o.direct && o.customerName != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Avatar(_initials(o.customerName!), size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          o.customerJobs == 0
                              ? TP(
                                  '${o.customerName} · first job on KAZI',
                                  '${o.customerName} · kazi ya kwanza KAZI',
                                )(lang)
                              : TP(
                                  '${o.customerName} · ${o.customerJobs} jobs done',
                                  '${o.customerName} · kazi ${o.customerJobs} zimekamilika',
                                )(lang),
                          style: sans(13, weight: 600, color: c.ink2),
                        ),
                      ),
                    ],
                  ),
                ],

                if (_declining) ...[
                  const SizedBox(height: 14),
                  Text(
                    const TP(
                      'Tell the customer why (optional)',
                      'Mwambie mteja sababu (si lazima)',
                    )(lang),
                    style: sans(12.5, weight: 700, color: c.ink2),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in _declineReasons)
                        KaziChip(
                          label: r(lang),
                          selected: _reason == r.en,
                          onTap: () => setState(
                            () => _reason = _reason == r.en ? null : r.en,
                          ),
                        ),
                    ],
                  ),
                ],

                if (_error != null) ErrorNote(_error!),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('offer-decline'),
                        onPressed: _busy
                            ? null
                            : () {
                                // A hire request asks why first; the customer
                                // picked this worker and deserves a reason.
                                if (o.direct && !_declining) {
                                  setState(() => _declining = true);
                                } else {
                                  _respond(accept: false);
                                }
                              },
                        child: Text(
                          _declining
                              ? const TP('Decline', 'Kataa')(lang)
                              : o.direct
                              ? const TP('Decline', 'Kataa')(lang)
                              : const TP('Pass', 'Pitisha')(lang),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('offer-accept'),
                        onPressed: _busy || _left == 0
                            ? null
                            : () => _respond(accept: true),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        child: Text(
                          o.direct
                              ? const TP('Accept request', 'Kubali ombi')(lang)
                              : const TP('Accept job', 'Kubali kazi')(lang),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  o.direct
                      ? const TP(
                          'If you decline, the customer is told and can ask someone else.',
                          'Ukikataa, mteja ataarifiwa na anaweza kumwomba mwingine.',
                        )(lang)
                      : const TP(
                          'If you pass, we offer it to the next worker nearby.',
                          'Ukipitisha, tutampa mfanyakazi mwingine wa karibu.',
                        )(lang),
                  style: sans(11.5, color: c.ink3, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// KAZI's commission, so the card can show what the worker actually keeps.
/// Matches the default on the server; the job screen shows the exact split.
const _feeRate = 0.08;

const _declineReasons = [
  TP('Too far for me', 'Ni mbali sana'),
  TP("I'm busy right now", 'Nina kazi nyingine sasa'),
  TP('The price is too low', 'Bei ni ndogo'),
  TP('Not work I do', 'Si kazi ninayofanya'),
];

String _initials(String name) {
  final parts = name.split(' ').where((p) => p.isNotEmpty).take(2);
  final out = parts.map((p) => p[0].toUpperCase()).join();
  return out.isEmpty ? '?' : out;
}

/// 45s, or 9:30 once there is more than a minute.
String _clock(int seconds) => seconds < 60
    ? '${seconds}s'
    : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: c.ink3),
        const SizedBox(width: 5),
        Text(text, style: sans(13, weight: 600, color: c.ink2)),
      ],
    );
  }
}

/// Every live offer for this worker. Renders nothing when there are none, so it
/// can sit at the top of any screen.
class OfferInbox extends ConsumerWidget {
  const OfferInbox({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(myOffersProvider).valueOrNull ?? const <Offer>[];
    if (offers.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        for (final offer in offers)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OfferCard(
              offer: offer,
              onResolved: () => ref.invalidate(myOffersProvider),
            ),
          ),
      ],
    );
  }
}
