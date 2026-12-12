import '../core/lifecycle.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../state/providers.dart';
import 'common.dart';

/// "Your registration is being reviewed", while it is.
///
/// Re-reads the account every half minute so an approval opens the app
/// without the person having to sign out and in again. Renders nothing once
/// they are approved.
class PendingBanner extends ConsumerStatefulWidget {
  const PendingBanner({super.key});

  @override
  ConsumerState<PendingBanner> createState() => _PendingBannerState();
}

class _PendingBannerState extends ConsumerState<PendingBanner> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!appForeground.value) return;
      if (ref.read(sessionProvider).user?.isPending ?? false) {
        ref.read(sessionProvider.notifier).refreshUser();
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).user;
    if (!(user?.isPending ?? false)) return const SizedBox.shrink();
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Container(
      key: const Key('pending-banner'),
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.accent.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.schedule_rounded, size: 20, color: c.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              const TP(
                'Your registration is being reviewed. You can look around now; hiring and working '
                    'open as soon as our team approves you.',
                'Usajili wako unakaguliwa. Unaweza kutazama sasa; kuajiri na kufanya kazi '
                    'kutafunguka timu yetu ikikuidhinisha.',
              )(lang),
              style: sans(13.5, weight: 600, color: c.ink, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown in place of posting a job or setting up work while the account is
/// still being reviewed, instead of a form the server would refuse.
class AwaitingApprovalScreen extends ConsumerWidget {
  const AwaitingApprovalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.brandSoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.hourglass_top_rounded,
                  color: c.brand,
                  size: 28,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                const TP('Almost there', 'Karibu tayari')(lang),
                style: display(28, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 10),
              Text(
                const TP(
                  'Our team is checking your document and home location. You can hire and work '
                      'as soon as they approve you — we will let you know.',
                  'Timu yetu inakagua kitambulisho chako na mahali unapoishi. Utaweza kuajiri na '
                      'kufanya kazi mara watakapokuidhinisha — tutakujulisha.',
                )(lang),
                style: sans(14.5, color: c.ink2, height: 1.5),
              ),
              const SizedBox(height: 20),
              KaziPill(
                const TP('Waiting for review', 'Inasubiri ukaguzi')(lang),
                tone: PillTone.accent,
                icon: Icons.schedule_rounded,
              ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(const TP('Back', 'Rudi')(lang)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// "Your account is suspended" with KAZI's reason, on the home screens.
///
/// A suspended person stays signed in so they can read this, see their jobs
/// and pay for finished work; taking or posting jobs is refused until KAZI
/// reinstates them.
class SuspendedBanner extends ConsumerWidget {
  const SuspendedBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).user;
    if (user == null || !user.isSuspended) return const SizedBox.shrink();
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Container(
      key: const Key('suspended-banner'),
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.dangerSoft,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(color: c.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.block_rounded, color: c.danger),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  const TP('Your account is suspended', 'Akaunti yako imesimamishwa')(lang),
                  style: sans(15.5, weight: 800, color: c.danger),
                ),
                if ((user.suspendedReason ?? '').isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    TP('Reason: ${user.suspendedReason}', 'Sababu: ${user.suspendedReason}')(lang),
                    style: sans(13.5, weight: 600, color: c.ink, height: 1.4),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  const TP(
                    'You cannot take or post jobs until KAZI reinstates it. You can still see your jobs and pay for finished work. To appeal, email msaada@kazi.co.tz.',
                    'Huwezi kuchukua wala kutuma kazi hadi KAZI iirudishe. Bado unaweza kuona kazi zako na kulipia kazi iliyokamilika. Kukata rufaa, tuma barua pepe msaada@kazi.co.tz.',
                  )(lang),
                  style: sans(12.5, color: c.ink2, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
