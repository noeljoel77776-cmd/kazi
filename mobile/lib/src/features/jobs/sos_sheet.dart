import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../state/providers.dart';

/// The SOS button in a job's top bar, while the job is under way.
///
/// A compact red pill with a softly pulsing ring: impossible to miss, but
/// calm — it sits beside the title rather than shouting over the screen.
class SosButton extends ConsumerStatefulWidget {
  const SosButton({super.key, required this.jobId});

  final String jobId;

  @override
  ConsumerState<SosButton> createState() => _SosButtonState();
}

/// The same strong red in light and dark: the theme's danger colour softens
/// in dark mode, and white "SOS" on salmon is hard to read.
const _sosRed = Color(0xFFD7263D);

class _SosButtonState extends ConsumerState<SosButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still for anyone who asked for less motion.
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _open() {
    HapticFeedback.heavyImpact();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _SosSheet(jobId: widget.jobId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(langProvider);
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Center(
        child: Semantics(
          button: true,
          label: const TP('SOS — get help', 'SOS — pata msaada')(lang),
          excludeSemantics: true,
          child: SizedBox(
            width: 64,
            height: 34,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // The ring: grows and fades behind the pill.
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, __) {
                    final t = Curves.easeOut.transform(_pulse.value);
                    return Container(
                      width: 64 + 14 * t,
                      height: 34 + 14 * t,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: _sosRed.withValues(alpha: 0.22 * (1 - t)),
                      ),
                    );
                  },
                ),
                Material(
                  color: _sosRed,
                  shape: const StadiumBorder(),
                  elevation: 0,
                  child: InkWell(
                    key: const Key('sos'),
                    customBorder: const StadiumBorder(),
                    onTap: _open,
                    child: Container(
                      width: 64,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: _sosRed.withValues(alpha: 0.35),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'SOS',
                            style: sans(
                              14,
                              weight: 900,
                              color: Colors.white,
                            ).copyWith(letterSpacing: 1.1, height: 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two things, both one tap: call the emergency services, and tell KAZI's
/// safety team who and where. Calling comes first — only the police or an
/// ambulance can come to the door.
class _SosSheet extends ConsumerStatefulWidget {
  const _SosSheet({required this.jobId});

  final String jobId;

  @override
  ConsumerState<_SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends ConsumerState<_SosSheet> {
  bool _sending = false;
  bool _sent = false;
  String? _error;

  Future<void> _alert() async {
    HapticFeedback.heavyImpact();
    setState(() {
      _sending = true;
      _error = null;
    });
    final here = await deviceLocation(timeout: const Duration(seconds: 6));
    try {
      await ref
          .read(apiProvider)
          .sos(widget.jobId, lat: here?.lat, lng: here?.lng);
      if (mounted) setState(() => _sent = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.dangerSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.sos_rounded, color: c.danger, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  const TP('Do you need help?', 'Unahitaji msaada?')(lang),
                  style: display(21, weight: 700, color: c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            const TP(
              'If you are in danger, call the emergency services first.',
              'Ukiwa hatarini, piga simu ya dharura kwanza.',
            )(lang),
            style: sans(14, color: c.ink2, height: 1.45),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const Key('sos-call'),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: '112')),
            style: FilledButton.styleFrom(
              backgroundColor: c.danger,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(56),
            ),
            icon: const Icon(Icons.call_rounded),
            label: Text(
              const TP('Call 112 — emergency', 'Piga 112 — dharura')(lang),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 10),
          if (_sent)
            Container(
              key: const Key('sos-sent'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.successSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: c.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      const TP(
                        'KAZI\'s safety team has your location and this job, and will call you.',
                        'Timu ya usalama ya KAZI ina eneo lako na kazi hii, na itakupigia.',
                      )(lang),
                      style: sans(13.5, weight: 600, color: c.ink),
                    ),
                  ),
                ],
              ),
            )
          else
            OutlinedButton.icon(
              key: const Key('sos-alert'),
              onPressed: _sending ? null : _alert,
              style: OutlinedButton.styleFrom(
                foregroundColor: c.danger,
                side: BorderSide(color: c.danger, width: 1.5),
                minimumSize: const Size.fromHeight(54),
              ),
              icon: _sending
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: c.danger,
                      ),
                    )
                  : const Icon(Icons.shield_outlined),
              label: Text(
                const TP(
                  'Alert KAZI safety team',
                  'Arifu timu ya usalama ya KAZI',
                )(lang),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: sans(13, weight: 600, color: c.danger)),
          ],
          const SizedBox(height: 8),
          Text(
            const TP(
              'Sends your location and this job to KAZI staff straight away.',
              'Inatuma eneo lako na kazi hii kwa wafanyakazi wa KAZI mara moja.',
            )(lang),
            textAlign: TextAlign.center,
            style: sans(12, color: c.ink3),
          ),
        ],
      ),
    );
  }
}
