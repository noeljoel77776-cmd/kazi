import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';

/// One way to get to a job: a maps app to drive or walk there, or a
/// ride-hailing app to be taken.
class _Way {
  const _Way({
    required this.name,
    required this.note,
    required this.icon,
    required this.open,
    this.probe,
    this.copiesAddress = false,
  });

  final String name;
  final TP note;
  final IconData icon;

  /// The link that opens the app at the job.
  final Uri open;

  /// A scheme that tells whether the app is installed; null when [open] is a
  /// web link the app itself picks up (or a browser falls back to).
  final Uri? probe;

  /// The app takes no destination from a link: the address is copied so it
  /// can be pasted there.
  final bool copiesAddress;
}

List<_Way> _ways(Address to, bool ios) {
  final at = '${to.lat},${to.lng}';
  final label = Uri.encodeComponent(to.line1);
  return [
    if (ios)
      _Way(
        name: 'Apple Maps',
        note: const TP('Directions', 'Maelekezo'),
        icon: Icons.map_rounded,
        open: Uri.parse('https://maps.apple.com/?daddr=$at&dirflg=d'),
      ),
    _Way(
      name: 'Google Maps',
      note: const TP('Turn-by-turn directions', 'Maelekezo hatua kwa hatua'),
      icon: Icons.navigation_rounded,
      open: ios
          ? Uri.parse('comgooglemaps://?daddr=$at&directionsmode=driving')
          : Uri.parse('google.navigation:q=$at&mode=d'),
      probe: ios ? Uri.parse('comgooglemaps://') : null,
    ),
    _Way(
      name: 'Waze',
      note: const TP('Directions with traffic', 'Maelekezo na msongamano'),
      icon: Icons.alt_route_rounded,
      open: Uri.parse('https://waze.com/ul?ll=$at&navigate=yes'),
      probe: Uri.parse('waze://'),
    ),
    _Way(
      name: 'Uber',
      note: const TP('Get a ride there', 'Pata usafiri hadi huko'),
      icon: Icons.local_taxi_rounded,
      open: Uri.parse(
        'https://m.uber.com/ul/?action=setPickup&pickup=my_location'
        '&dropoff[latitude]=${to.lat}&dropoff[longitude]=${to.lng}'
        '&dropoff[nickname]=$label',
      ),
      probe: Uri.parse('uber://'),
    ),
    _Way(
      name: 'Bolt',
      note: const TP(
        'Get a ride — address copied to paste',
        'Pata usafiri — anwani imenakiliwa ubandike',
      ),
      icon: Icons.electric_bolt_rounded,
      open: Uri.parse('bolt://'),
      probe: Uri.parse('bolt://'),
      copiesAddress: true,
    ),
  ];
}

/// "How do you want to get there?" — every maps and ride app the worker has,
/// so they go the way they trust: drive with Google Maps or Waze, or call a
/// Bolt or Uber to the job. On Android, "Other apps" hands the location to
/// the phone itself, which lists every app that can take it.
Future<void> showNavigateSheet(
  BuildContext context,
  Address to,
  Lang lang,
) async {
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  final ways = _ways(to, ios);
  final installed = <String, bool>{};
  for (final w in ways) {
    installed[w.name] = w.probe == null || await canLaunchUrl(w.probe!);
  }
  if (!context.mounted) return;
  final available = ways.where((w) => installed[w.name] ?? false).toList();

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) {
      final c = sheet.kazi;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              const TP('How do you want to get there?', 'Unataka kufikaje?')(
                lang,
              ),
              style: display(20, weight: 700, color: c.ink),
            ),
            const SizedBox(height: 4),
            Text(
              to.line1,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sans(13.5, color: c.ink2),
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(KaziRadius.card),
                border: Border.all(color: c.line),
              ),
              child: Column(
                children: [
                  for (final (i, w) in available.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 64, color: c.line),
                    _WayRow(
                      key: Key(
                        'navigate-${w.name.toLowerCase().replaceAll(' ', '-')}',
                      ),
                      way: w,
                      lang: lang,
                      onTap: () async {
                        Navigator.of(sheet).pop();
                        if (w.copiesAddress) {
                          await Clipboard.setData(
                            ClipboardData(text: to.line1),
                          );
                        }
                        await launchUrl(
                          w.open,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                  ],
                  if (!ios) ...[
                    Divider(height: 1, indent: 64, color: c.line),
                    _WayRow(
                      key: const Key('navigate-other'),
                      way: _Way(
                        name: const TP('Other apps', 'Programu nyingine')(lang),
                        note: const TP(
                          'Choose any app on your phone',
                          'Chagua programu yoyote kwenye simu',
                        ),
                        icon: Icons.apps_rounded,
                        open: Uri.parse(
                          'geo:${to.lat},${to.lng}?q=${to.lat},${to.lng}(${Uri.encodeComponent(to.line1)})',
                        ),
                      ),
                      lang: lang,
                      onTap: () async {
                        Navigator.of(sheet).pop();
                        await launchUrl(
                          Uri.parse(
                            'geo:${to.lat},${to.lng}?q=${to.lat},${to.lng}(${Uri.encodeComponent(to.line1)})',
                          ),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              key: const Key('navigate-copy'),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: '${to.line1}\n${to.lat}, ${to.lng}'),
                );
                if (sheet.mounted) Navigator.of(sheet).pop();
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(
                const TP('Copy address and pin', 'Nakili anwani na alama')(
                  lang,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _WayRow extends StatelessWidget {
  const _WayRow({
    super.key,
    required this.way,
    required this.lang,
    required this.onTap,
  });

  final _Way way;
  final Lang lang;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: c.brandSoft,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(way.icon, size: 20, color: c.brand),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(way.name, style: sans(15, weight: 700, color: c.ink)),
                  Text(way.note(lang), style: sans(12.5, color: c.ink3)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.ink3),
          ],
        ),
      ),
    );
  }
}
