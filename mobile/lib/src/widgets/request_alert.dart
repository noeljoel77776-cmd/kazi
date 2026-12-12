import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/formatting.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../features/jobs/offer_card.dart';
import '../router.dart';
import '../state/providers.dart';

/// "New job near you", over whatever screen the worker is on.
///
/// An offer lasts seconds. The inbox lives on Home and Jobs, so a worker
/// checking their account or reading a job would miss it entirely; this
/// floats above every screen instead. Tapping it opens the request in a
/// sheet to accept or decline without losing their place.
///
/// A new request arrives with a sound and a firm tap, on the same frame it
/// appears — the one moment in the app that earns both.
class RequestAlert extends ConsumerStatefulWidget {
  const RequestAlert({super.key});

  @override
  ConsumerState<RequestAlert> createState() => _RequestAlertState();
}

class _RequestAlertState extends ConsumerState<RequestAlert> {
  final _announced = <String>{};

  /// When each offer runs out, by this phone's clock. The server's
  /// `secondsRemaining` is only as fresh as the last poll; counting down from
  /// a deadline keeps the banner moving every second in between.
  final _deadlines = <String, DateTime>{};
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // The countdown on the banner moves every second.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int _left(Offer o) {
    final due = _deadlines.putIfAbsent(
      o.id,
      () => DateTime.now().add(Duration(seconds: o.secondsRemaining)),
    );
    final left = due.difference(DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }

  /// What each of the worker's bids looked like at the last poll, to notice
  /// the moments that need them: a counter-offer, or their price accepted.
  final _bidState = <String, (bool, String)>{};

  void _watchBids(List<MyBid> bids) {
    final first = _bidState.isEmpty;
    for (final b in bids) {
      final was = _bidState[b.bidId];
      _bidState[b.bidId] = (b.yourMove, b.status);
      if (first || was == null) continue;
      final accepted = b.status == 'accepted' && was.$2 != 'accepted';
      final countered = b.yourMove && !was.$1 && !accepted;
      if (!accepted && !countered) continue;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      final lang = ref.read(langProvider);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Text(
            accepted
                ? TP(
                    'Your price was accepted — ${b.jobTask}',
                    'Bei yako imekubaliwa — ${b.jobTask}',
                  )(lang)
                : TP(
                    'Counter-offer on ${b.jobTask}: ${tsh(b.currentAmount)}',
                    'Bei mpya kwa ${b.jobTask}: ${tsh(b.currentAmount)}',
                  )(lang),
          ),
          action: SnackBarAction(
            label: const TP('Open', 'Fungua')(lang),
            onPressed: () => ref.read(routerProvider).push('/jobs/${b.jobId}'),
          ),
        ),
      );
    }
  }

  void _announce(List<Offer> offers) {
    final fresh = offers.where((o) => !_announced.contains(o.id)).toList();
    if (fresh.isEmpty) return;
    _announced.addAll(fresh.map((o) => o.id));
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    // Like a ride-hailing request: it comes up by itself, ready to answer.
    // Swiping it away leaves the banner until the window closes.
    if (!_sheetOpen) _open(fresh.first);
  }

  bool _sheetOpen = false;

  Future<void> _open(Offer offer) async {
    final navigator = rootNavigatorKey.currentContext;
    if (navigator == null || _sheetOpen) return;
    _sheetOpen = true;
    await showModalBottomSheet<void>(
      // Over the whole app, so the tab bar never covers it.
      useRootNavigator: true,
      context: navigator,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: OfferCard(
          offer: offer,
          onResolved: () {
            ref.invalidate(myOffersProvider);
            if (Navigator.of(sheet).canPop()) Navigator.of(sheet).pop();
          },
          onAccepted: (jobId) {
            Navigator.of(sheet).pop();
            ref.read(routerProvider).push('/jobs/$jobId');
          },
        ),
      ),
    );
    _sheetOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    final offers = ref.watch(myOffersProvider).valueOrNull ?? const <Offer>[];
    ref.listen(
      myOffersProvider,
      (_, next) => _announce(next.valueOrNull ?? const []),
    );
    ref.listen(
      myBidsProvider,
      (_, next) => _watchBids(next.valueOrNull ?? const []),
    );
    final router = ref.watch(routerProvider);

    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        // Home and Jobs already show the full card in their inbox.
        final inboxShowing = path == '/' || path == '/jobs';
        final offer = offers
            .where((o) => path != '/jobs/${o.jobId}')
            .cast<Offer?>()
            .firstWhere((_) => true, orElse: () => null);
        final show = offer != null && !inboxShowing;
        final reduce = context.reduceMotion;

        return Align(
          alignment: Alignment.topCenter,
          child: SafeArea(
            child: AnimatedSlide(
              // Drops in from the top edge and leaves the same way.
              offset: show ? Offset.zero : const Offset(0, -1.4),
              duration: reduce ? Duration.zero : KaziMotion.slow,
              curve: show ? KaziMotion.settle : KaziMotion.exit,
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: KaziMotion.base,
                child: IgnorePointer(
                  ignoring: !show,
                  child: offer == null
                      ? const SizedBox.shrink()
                      : _Banner(
                          offer: offer,
                          left: _left(offer),
                          more: offers.length - 1,
                          onTap: () => _open(offer),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Banner extends ConsumerWidget {
  const _Banner({
    required this.offer,
    required this.left,
    required this.more,
    required this.onTap,
  });
  final Offer offer;
  final int left;
  final int more;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final title = offer.direct
        ? TP(
            'Hire request from ${offer.customerName ?? 'a customer'}',
            'Ombi la kazi kutoka kwa ${offer.customerName ?? 'mteja'}',
          )(lang)
        : const TP('New job near you', 'Kazi mpya karibu nawe')(lang);
    final detail = [
      offer.task ?? offer.serviceName ?? '',
      '${offer.distanceKm.toStringAsFixed(1)} km',
      if (more > 0) TP('+$more more', '+$more zaidi')(lang),
    ].where((s) => s.isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          liveRegion: true,
          label: '$title. $detail',
          child: GestureDetector(
            key: const Key('request-alert'),
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    // Colour on a solid-enough layer so the text stays legible
                    // over whatever scrolls beneath.
                    color: context.brandFill.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          offer.direct
                              ? Icons.person_pin_rounded
                              : Icons.bolt_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(
                                14.5,
                                weight: 800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(
                                12.5,
                                weight: 600,
                                color: Colors.white.withValues(alpha: 0.88),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          const TP('View', 'Tazama')(lang),
                          style: sans(13, weight: 800, color: c.brand),
                        ),
                      ),
                      if (left > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          left >= 60
                              ? '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}'
                              : '${left}s',
                          style: sans(12, weight: 800, color: Colors.white),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
