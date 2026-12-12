import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../widgets/kazi_map.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/language_toggle.dart';
import '../../widgets/media_picker.dart';

/// Registration: who they are, a citizenship document, and where they live.
///
/// Every customer and worker goes through it before they can hire or work, and
/// an administrator approves it. The same four steps as the web. Location must
/// be on: the home pin is checked against where the phone actually was.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

const _documents = [
  ('national_id', TP('National ID (NIDA)', 'Kitambulisho cha Taifa (NIDA)')),
  ('passport', TP('Passport', 'Pasipoti')),
  ('voter_id', TP("Voter's card", 'Kadi ya mpiga kura')),
  ('birth_certificate', TP('Birth certificate', 'Cheti cha kuzaliwa')),
];

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  int _step = 0;
  String? _intent;
  late final _name = TextEditingController(
    text: ref.read(sessionProvider).user?.fullName ?? '',
  );
  final _number = TextEditingController();
  String _docType = 'national_id';
  List<Media> _doc = const [];

  // Location step.
  bool _locating = false;
  FixProblem? _problem;
  Coords? _gps;
  double? _accuracy;
  LatLng? _pin;
  String? _place;

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).user;
    _intent = user?.intent;
  }

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _problem = null;
    });
    final fix = await preciseFix();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _problem = fix.problem;
      _gps = fix.coords;
      _accuracy = fix.accuracy;
      if (fix.coords != null) _pin ??= LatLng(fix.coords!.lat, fix.coords!.lng);
    });
    if (_pin != null) await _lookUpPlace();
  }

  Future<void> _lookUpPlace() async {
    final pin = _pin;
    if (pin == null) return;
    try {
      final place = await ref
          .read(apiProvider)
          .reverseGeocode(pin.latitude, pin.longitude);
      if (mounted && _pin == pin) {
        setState(() => _place = place.resolved ? place.label : null);
      }
    } on ApiException {
      /* the pin is enough; the name is a courtesy */
    }
  }

  void _go(int step) {
    setState(() {
      _step = step;
      _error = null;
    });
    if (step == 3 && _gps == null && !_locating) _locate();
  }

  Future<void> _submit() async {
    final gps = _gps, pin = _pin;
    if (gps == null || pin == null || _doc.isEmpty || _intent == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiProvider);
    try {
      final user = ref.read(sessionProvider).user;
      final name = _name.text.trim();
      if (name.isNotEmpty && name != user?.fullName) {
        await api.updateMe({'full_name': name});
      }
      await api.submitRegistration(
        intent: _intent!,
        documentType: _docType,
        documentMediaId: _doc.first.id,
        documentNumber: _number.text,
        lat: pin.latitude,
        lng: pin.longitude,
        gpsLat: gps.lat,
        gpsLng: gps.lng,
        accuracyM: _accuracy,
        placeLabel: _place,
      );
      HapticFeedback.mediumImpact();
      // The router sees a pending account and opens the app.
      await ref.read(sessionProvider.notifier).refreshUser();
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
    final user = ref.watch(sessionProvider).user;
    const steps = [
      TP('You', 'Wewe'),
      TP('Name', 'Jina'),
      TP('Document', 'Kitambulisho'),
      TP('Home', 'Nyumbani'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(const TP('Register', 'Jisajili')(lang)),
        leading: _step == 0
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: const TP('Back', 'Rudi')(lang),
                onPressed: () => _go(_step - 1),
              ),
        actions: [
          const Center(child: LanguageToggle()),
          TextButton(
            onPressed: () => ref.read(sessionProvider.notifier).signOut(),
            child: Text(const TP('Sign out', 'Toka')(lang)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Progress: four bars, the current one named.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Row(
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: i <= _step ? c.brand : c.line,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            steps[i](lang),
                            style: sans(
                              11.5,
                              weight: 700,
                              color: i == _step ? c.ink : c.ink3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                children: [
                  if (user?.identityStatus == 'rejected' && _step == 0)
                    _RejectedNote(note: user?.identityNote),
                  ...switch (_step) {
                    0 => _who(c, lang),
                    1 => _nameStep(c, lang),
                    2 => _documentStep(c, lang),
                    _ => _homeStep(c, lang),
                  },
                  if (_error != null) ErrorNote(_error!),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: FilledButton(
                key: const Key('register-next'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _canContinue && !_busy
                    ? () => _step < 3 ? _go(_step + 1) : _submit()
                    : null,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _step < 3
                            ? const TP('Continue', 'Endelea')(lang)
                            : const TP('Send for review', 'Tuma ikaguliwe')(
                                lang,
                              ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _canContinue => switch (_step) {
    0 => _intent != null,
    1 => _name.text.trim().length >= 3,
    2 => _doc.isNotEmpty,
    _ => _gps != null && _pin != null,
  };

  List<Widget> _who(KaziColors c, Lang lang) => [
    Text(
      const TP('How will you use KAZI?', 'Utatumiaje KAZI?')(lang),
      style: display(26, weight: 700, color: c.ink),
    ),
    const SizedBox(height: 8),
    Text(
      const TP(
        'Everyone on KAZI is checked by our team before they can hire or work. '
            'It takes a few minutes.',
        'Kila mtu kwenye KAZI hukaguliwa na timu yetu kabla ya kuajiri au kufanya kazi. '
            'Inachukua dakika chache.',
      )(lang),
      style: sans(14, color: c.ink2, height: 1.5),
    ),
    const SizedBox(height: 22),
    _Choice(
      key: const Key('intent-hire'),
      icon: Icons.person_search_rounded,
      title: const TP('I need tasks done', 'Nahitaji kazi zifanyike')(lang),
      body: const TP(
        'Task provider: post jobs and hire workers near you.',
        'Mtoa kazi: tuma kazi na uajiri wafanyakazi wa karibu.',
      )(lang),
      selected: _intent == 'hire',
      onTap: () => setState(() => _intent = 'hire'),
    ),
    const SizedBox(height: 12),
    _Choice(
      key: const Key('intent-work'),
      icon: Icons.handyman_rounded,
      title: const TP('I want to work', 'Nataka kufanya kazi')(lang),
      body: const TP(
        'Worker: take jobs nearby and get paid.',
        'Mfanyakazi: pokea kazi za karibu upate malipo.',
      )(lang),
      selected: _intent == 'work',
      onTap: () => setState(() => _intent = 'work'),
    ),
  ];

  List<Widget> _nameStep(KaziColors c, Lang lang) => [
    Text(
      const TP('Your full name', 'Jina lako kamili')(lang),
      style: display(26, weight: 700, color: c.ink),
    ),
    const SizedBox(height: 8),
    Text(
      const TP(
        'As it is written on your document.',
        'Kama lilivyoandikwa kwenye kitambulisho.',
      )(lang),
      style: sans(14, color: c.ink2, height: 1.5),
    ),
    const SizedBox(height: 20),
    TextField(
      key: const Key('register-name'),
      controller: _name,
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: const TP('Full name', 'Jina kamili')(lang),
      ),
    ),
  ];

  List<Widget> _documentStep(KaziColors c, Lang lang) => [
    Text(
      const TP('Proof of citizenship', 'Uthibitisho wa uraia')(lang),
      style: display(26, weight: 700, color: c.ink),
    ),
    const SizedBox(height: 8),
    Text(
      const TP(
        'A clear photo of one Tanzanian document. Only our review team sees it.',
        'Picha safi ya kitambulisho kimoja cha Tanzania. Ni timu ya ukaguzi pekee itakayokiona.',
      )(lang),
      style: sans(14, color: c.ink2, height: 1.5),
    ),
    const SizedBox(height: 18),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (key, label) in _documents)
          KaziChip(
            label: label(lang),
            selected: _docType == key,
            onTap: () => setState(() => _docType = key),
          ),
      ],
    ),
    const SizedBox(height: 18),
    MediaPicker(
      kind: 'verification_document',
      value: _doc,
      max: 1,
      label: const TP('Photo of the document', 'Picha ya kitambulisho')(lang),
      hint: const TP(
        'Lay it flat, in good light, with all four corners showing.',
        'Kiweke sawa, kwenye mwanga mzuri, pembe zote nne zionekane.',
      )(lang),
      onChanged: (v) => setState(() => _doc = v),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _number,
      decoration: InputDecoration(
        labelText: const TP(
          'Document number (optional)',
          'Namba ya kitambulisho (si lazima)',
        )(lang),
      ),
    ),
  ];

  List<Widget> _homeStep(KaziColors c, Lang lang) {
    final pin = _pin;
    return [
      Text(
        const TP('Where you live', 'Unapoishi')(lang),
        style: display(26, weight: 700, color: c.ink),
      ),
      const SizedBox(height: 8),
      Text(
        const TP(
          'Location must be on. Move the pin to your home if it is not exactly right — tap the map.',
          'Mahali (location) lazima pawe pamewashwa. Sogeza pini hadi nyumbani kwako kama si sahihi — gusa ramani.',
        )(lang),
        style: sans(14, color: c.ink2, height: 1.5),
      ),
      const SizedBox(height: 18),
      if (_locating)
        const LoadingBlock(height: 280)
      else if (_problem != null)
        _LocationProblem(problem: _problem!, onRetry: _locate)
      else if (pin != null) ...[
        _PinMap(
          pin: pin,
          gps: _gps == null ? null : LatLng(_gps!.lat, _gps!.lng),
          onMove: (p) {
            setState(() {
              _pin = p;
              _place = null;
            });
            _lookUpPlace();
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(Icons.home_rounded, size: 18, color: c.brand),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _place ??
                    '${pin.latitude.toStringAsFixed(5)}, ${pin.longitude.toStringAsFixed(5)}',
                style: sans(14, weight: 700, color: c.ink),
              ),
            ),
          ],
        ),
        if (_gps != null && _distanceFromPhone > 1000) ...[
          const SizedBox(height: 8),
          Text(
            TP(
              'The pin is ${(_distanceFromPhone / 1000).toStringAsFixed(1)} km from your phone. '
                  "That's fine if you are not at home — the reviewer will see both.",
              'Pini iko km ${(_distanceFromPhone / 1000).toStringAsFixed(1)} kutoka simu yako. '
                  'Ni sawa kama hauko nyumbani — mkaguzi ataona zote mbili.',
            )(lang),
            style: sans(12.5, color: c.ink3, height: 1.45),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              setState(
                () => _pin = _gps == null ? _pin : LatLng(_gps!.lat, _gps!.lng),
              );
              _locate();
            },
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: Text(
              const TP('Use where I am now', 'Tumia nilipo sasa')(lang),
            ),
          ),
        ),
      ],
    ];
  }

  double get _distanceFromPhone {
    final gps = _gps, pin = _pin;
    if (gps == null || pin == null) return 0;
    return Geolocator.distanceBetween(
      gps.lat,
      gps.lng,
      pin.latitude,
      pin.longitude,
    );
  }
}

class _RejectedNote extends ConsumerWidget {
  const _RejectedNote({this.note});
  final String? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.dangerSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            const TP(
              'Your registration was not approved',
              'Usajili wako haukuidhinishwa',
            )(lang),
            style: sans(14, weight: 800, color: c.danger),
          ),
          if (note != null && note!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(note!, style: sans(13.5, color: c.ink, height: 1.45)),
          ],
          const SizedBox(height: 4),
          Text(
            const TP('Fix it and send it again.', 'Rekebisha kisha tuma tena.')(
              lang,
            ),
            style: sans(13, color: c.ink2),
          ),
        ],
      ),
    );
  }
}

class _LocationProblem extends ConsumerWidget {
  const _LocationProblem({required this.problem, required this.onRetry});
  final FixProblem problem;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final (title, body) = switch (problem) {
      FixProblem.servicesOff => (
        const TP('Location is off', 'Location imezimwa'),
        const TP(
          'Turn on location in your phone settings, then try again.',
          'Washa location kwenye mipangilio ya simu, kisha jaribu tena.',
        ),
      ),
      FixProblem.deniedForever => (
        const TP(
          'KAZI is not allowed to use location',
          'KAZI hairuhusiwi kutumia location',
        ),
        const TP(
          'Allow location for KAZI in your phone settings. Registration needs it.',
          'Ruhusu location kwa KAZI kwenye mipangilio ya simu. Usajili unaihitaji.',
        ),
      ),
      FixProblem.denied => (
        const TP(
          'Location permission needed',
          'Ruhusa ya location inahitajika',
        ),
        const TP(
          'Registration checks your home against where your phone is. Allow location to continue.',
          'Usajili hulinganisha nyumbani kwako na simu ilipo. Ruhusu location kuendelea.',
        ),
      ),
      FixProblem.noFix => (
        const TP(
          "Couldn't find your position",
          'Hatukuweza kupata mahali ulipo',
        ),
        const TP(
          'Move near a window or outside and try again.',
          'Sogea karibu na dirisha au nje kisha jaribu tena.',
        ),
      ),
    };
    return KaziCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.location_off_rounded, color: c.danger, size: 28),
          const SizedBox(height: 10),
          Text(title(lang), style: sans(16, weight: 800, color: c.ink)),
          const SizedBox(height: 4),
          Text(body(lang), style: sans(13.5, color: c.ink2, height: 1.45)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: onRetry,
                child: Text(const TP('Try again', 'Jaribu tena')(lang)),
              ),
              if (problem == FixProblem.servicesOff)
                OutlinedButton(
                  onPressed: Geolocator.openLocationSettings,
                  child: Text(
                    const TP('Open settings', 'Fungua mipangilio')(lang),
                  ),
                ),
              if (problem == FixProblem.deniedForever)
                OutlinedButton(
                  onPressed: Geolocator.openAppSettings,
                  child: Text(
                    const TP('Open settings', 'Fungua mipangilio')(lang),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A map with the home pin; a tap moves it. The phone's own fix shows as a dot
/// so the person can see how far the two are apart.
class _PinMap extends StatelessWidget {
  const _PinMap({required this.pin, required this.gps, required this.onMove});
  final LatLng pin;
  final LatLng? gps;
  final ValueChanged<LatLng> onMove;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return SizedBox(
      height: 280,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: FlutterMap(
          options: MapOptions(
            backgroundColor: kaziMapBackground(context),
            initialCenter: pin,
            initialZoom: 16,
            onTap: (_, p) => onMove(p),
            interactionOptions: const InteractionOptions(
              flags:
                  InteractiveFlag.pinchZoom |
                  InteractiveFlag.drag |
                  InteractiveFlag.doubleTapZoom,
            ),
          ),
          children: [
            ...kaziTiles(context),
            MarkerLayer(
              markers: [
                if (gps != null)
                  Marker(
                    point: gps!,
                    width: 18,
                    height: 18,
                    child: Container(
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                    ),
                  ),
                Marker(
                  point: pin,
                  width: 44,
                  height: 44,
                  alignment: Alignment.topCenter,
                  child: Icon(
                    Icons.location_on_rounded,
                    size: 44,
                    color: c.brand,
                  ),
                ),
              ],
            ),
            // The tile licence asks for credit on every map.
            RichAttributionWidget(
              attributions: [
                for (final c in kaziMapCredits) TextSourceAttribution(c),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Semantics(
      selected: selected,
      button: true,
      child: KaziCard(
        onTap: onTap,
        active: selected,
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? c.brand : c.brandSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                icon,
                size: 23,
                color: selected ? Colors.white : c.brand,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: sans(15.5, weight: 700, color: c.ink)),
                  const SizedBox(height: 3),
                  Text(body, style: sans(13, color: c.ink2, height: 1.4)),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 22,
              color: selected ? c.brand : c.ink3,
            ),
          ],
        ),
      ),
    );
  }
}
