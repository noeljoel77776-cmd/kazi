import 'dart:async';

import 'package:flutter/material.dart';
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
  const OfferCard({super.key, required this.offer, this.onResolved});

  final Offer offer;
  final VoidCallback? onResolved;

  @override
  ConsumerState<OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends ConsumerState<OfferCard> {
  Timer? _tick;
  late int _left = widget.offer.secondsRemaining;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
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
        ref.invalidate(workerJobsProvider);
        if (mounted) context.push('/jobs/${widget.offer.jobId}');
      } else {
        await api.declineOffer(widget.offer.jobId);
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
    final expiring = _left <= 10;

    return KaziCard(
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
                  Icons.bolt_rounded,
                  size: 17,
                  color: expiring ? c.danger : c.brand,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    const TP('New job for you', 'Kazi mpya kwako')(lang),
                    style: sans(
                      12.5,
                      weight: 800,
                      color: expiring ? c.danger : c.brand,
                    ),
                  ),
                ),
                Text(
                  '${_left}s',
                  style: sans(
                    13,
                    weight: 800,
                    color: expiring ? c.danger : c.brand,
                  ),
                ),
              ],
            ),
          ),
          ClipRRect(
            child: LinearProgressIndicator(
              value: (_left / 45).clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: c.surface2,
              valueColor: AlwaysStoppedAnimation(expiring ? c.danger : c.brand),
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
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
                          Text(
                            tsh(widget.offer.quotedPrice),
                            style: display(28, weight: 800, color: c.ink),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            const TP('offered for this job', 'kwa kazi hii')(lang),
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
                          text: '${widget.offer.distanceKm.toStringAsFixed(1)} km',
                        ),
                        const SizedBox(height: 6),
                        _Fact(
                          icon: Icons.schedule_rounded,
                          text: '${widget.offer.etaMinutes} '
                              '${const TP('min away', 'dk mbali')(lang)}',
                        ),
                      ],
                    ),
                  ],
                ),

                if (_error != null) ErrorNote(_error!),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _respond(accept: false),
                        child: Text(const TP('Pass', 'Pitisha')(lang)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _busy || _left == 0
                            ? null
                            : () => _respond(accept: true),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        child: Text(
                          const TP('Accept job', 'Kubali kazi')(lang),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  const TP(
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
