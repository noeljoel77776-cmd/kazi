import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/service_icons.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/media_picker.dart';

/// Becoming a worker, and running that side of the account afterwards.
///
/// Until this existed the supply side of the marketplace had no way in: the
/// API could register a worker, set their prices and take their documents, and
/// no screen called any of it, so every worker in the system came from the
/// seed script.
class WorkScreen extends ConsumerWidget {
  const WorkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final profile = ref.watch(myWorkerProfileProvider);

    return Scaffold(
      appBar: AppBar(
        // Signing up it is an invitation; once they work here it is theirs.
        title: Text(
          profile.valueOrNull == null
              ? const TP('Work on KAZI', 'Fanya kazi KAZI')(lang)
              : const TP('Your work', 'Kazi yako')(lang),
        ),
      ),
      body: SafeArea(
        child: profile.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(20),
            child: LoadingBlock(height: 180),
          ),
          error: (e, __) => Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorNote(
              '$e',
              onRetry: () => ref.invalidate(myWorkerProfileProvider),
            ),
          ),
          data: (worker) => worker == null
              ? const _RegisterForm()
              : _ManageWork(worker: worker),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- registering

class _RegisterForm extends ConsumerStatefulWidget {
  const _RegisterForm();

  @override
  ConsumerState<_RegisterForm> createState() => _RegisterFormState();
}

class _RegisterFormState extends ConsumerState<_RegisterForm> {
  final _headline = TextEditingController();
  final _bio = TextEditingController();
  final _picked = <String>{};
  double _radius = 10;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _headline.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _submit(ResolvedLocation location) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiProvider)
          .saveWorkerProfile(
            headline: _headline.text.trim(),
            bio: _bio.text.trim(),
            lat: location.coords.lat,
            lng: location.coords.lng,
            radiusKm: _radius,
            serviceSlugs: _picked.toList(),
          );
      // Registering grants the worker role, so the session has to be reread or
      // the app keeps treating them as a customer — no work board, no offers.
      await ref.read(sessionProvider.notifier).restore();
      ref.invalidate(myWorkerProfileProvider);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final services =
        ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final location = ref.watch(customerLocationProvider).valueOrNull;
    final place = ref.watch(currentPlaceProvider).valueOrNull;
    final ready =
        _headline.text.trim().isNotEmpty &&
        _picked.isNotEmpty &&
        location != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Text(
          const TP(
            'Get paid for what you already do',
            'Lipwa kwa kile unachokifanya',
          )(lang),
          style: display(24, weight: 700, color: c.ink),
        ),
        const SizedBox(height: 6),
        Text(
          const TP(
            'Tell us what you do and where. Customers nearby will start seeing '
                'you, and you choose which jobs to take.',
            'Tuambie unafanya nini na wapi. Wateja wa karibu watakuona, nawe '
                'utachagua kazi za kufanya.',
          )(lang),
          style: sans(14, color: c.ink2, height: 1.5),
        ),
        const SizedBox(height: 22),

        SectionHeader(const TP('What do you do?', 'Unafanya nini?')(lang)),
        if (services.isEmpty)
          const LoadingBlock(height: 90)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in services)
                KaziChip(
                  label: s.name(lang == Lang.sw),
                  selected: _picked.contains(s.slug),
                  onTap: () => setState(() {
                    _picked.contains(s.slug)
                        ? _picked.remove(s.slug)
                        : _picked.add(s.slug);
                  }),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Text(
          const TP('Pick every one you can do.', 'Chagua zote unazoweza.')(
            lang,
          ),
          style: sans(12.5, color: c.ink3),
        ),

        const SizedBox(height: 22),
        SectionHeader(
          const TP('How you describe yourself', 'Jinsi unavyojieleza')(lang),
        ),
        TextField(
          controller: _headline,
          maxLength: 160,
          onChanged: (_) => setState(() {}),
          style: sans(15, color: c.ink),
          decoration: InputDecoration(
            counterText: '',
            hintText: const TP(
              'e.g. Gardener with my own mower',
              'mfano Mkulima mwenye mashine yangu',
            )(lang),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _bio,
          maxLines: 3,
          maxLength: 400,
          style: sans(14, color: c.ink),
          decoration: InputDecoration(
            counterText: '',
            hintText: const TP(
              'Anything else a customer should know (optional)',
              'Kingine mteja anapaswa kujua (si lazima)',
            )(lang),
          ),
        ),

        const SizedBox(height: 22),
        SectionHeader(const TP('Where you work', 'Unapofanyia kazi')(lang)),
        KaziCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.my_location_rounded, size: 16, color: c.brand),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      place?.label ??
                          const TP('Finding you…', 'Inakutafuta…')(lang),
                      style: sans(14, weight: 700, color: c.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                const TP(
                  'Taken from your phone. Jobs are offered to you from here.',
                  'Imetoka kwenye simu yako. Kazi zitatoka hapa.',
                )(lang),
                style: sans(12.5, color: c.ink3, height: 1.4),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    const TP('How far you travel', 'Unasafiri umbali gani')(
                      lang,
                    ),
                    style: sans(13, weight: 600, color: c.ink2),
                  ),
                  const Spacer(),
                  Text(
                    '${_radius.round()} km',
                    style: sans(14, weight: 800, color: c.brand),
                  ),
                ],
              ),
              Slider(
                value: _radius,
                min: 1,
                max: 50,
                divisions: 49,
                onChanged: (v) => setState(() => _radius = v),
              ),
            ],
          ),
        ),

        if (_error != null) ...[const SizedBox(height: 14), ErrorNote(_error!)],

        const SizedBox(height: 20),
        FilledButton(
          onPressed: !ready || _busy ? null : () => _submit(location),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: Text(
            const TP('Start working on KAZI', 'Anza kufanya kazi KAZI')(lang),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          const TP(
            'You can change any of this later, and you are never obliged to '
                'accept a job.',
            'Unaweza kubadilisha haya baadaye, na hulazimiki kukubali kazi.',
          )(lang),
          textAlign: TextAlign.center,
          style: sans(12, color: c.ink3, height: 1.45),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- managing

class _ManageWork extends ConsumerStatefulWidget {
  const _ManageWork({required this.worker});
  final Worker worker;

  @override
  ConsumerState<_ManageWork> createState() => _ManageWorkState();
}

class _ManageWorkState extends ConsumerState<_ManageWork> {
  bool _busy = false;
  String? _error;
  List<Media> _documents = const [];

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(myWorkerProfileProvider);
      // A submitted request has to show as pending straight away, or the form
      // stays on screen offering a second one the API would refuse.
      ref.invalidate(myVerificationsProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
      // Also where the person is looking: the note sits at the foot of a
      // long page, and a save that failed out of sight looked like a button
      // that did nothing.
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final w = widget.worker;
    final available = w.availability == 'available';
    final onJob = w.availability == 'busy';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        if (_error != null) ...[ErrorNote(_error!), const SizedBox(height: 12)],

        KaziCard(
          active: available,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      onJob
                          ? const TP("You're on a job", 'Uko kazini')(lang)
                          : available
                          ? const TP('You are available', 'Upo tayari')(lang)
                          : const TP('You are off duty', 'Umepumzika')(lang),
                      style: display(18, weight: 700, color: c.ink),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      onJob
                          ? const TP(
                              'New requests pause until this job is done.',
                              'Maombi mapya yanasubiri hadi umalize kazi hii.',
                            )(lang)
                          : available
                          ? const TP(
                              'Jobs nearby can be offered to you.',
                              'Kazi za karibu zinaweza kupewa wewe.',
                            )(lang)
                          : const TP(
                              'You will not be offered new jobs.',
                              'Hutapewa kazi mpya.',
                            )(lang),
                      style: sans(13, color: c.ink2, height: 1.4),
                    ),
                  ],
                ),
              ),
              // The system switch: on iOS it is the one people already know,
              // with its own feel under the thumb.
              // No switch mid-job: going "off duty" on the way to a customer
              // is not a thing, and it said the opposite of the home screen.
              if (!onJob)
                Switch.adaptive(
                  value: available,
                  activeTrackColor: Theme.of(context).colorScheme.primary,
                  onChanged: _busy
                      ? null
                      : (on) => _run(
                          () => ref
                              .read(apiProvider)
                              .setAvailability(on ? 'available' : 'offline'),
                        ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 22),
        // What customers read first on their profile — theirs to change.
        SectionHeader(
          const TP('Your profile', 'Wasifu wako')(lang),
          action: TextButton(
            key: const Key('edit-work-profile'),
            onPressed: _busy ? null : () => _editProfile(context, w),
            child: Text(const TP('Edit', 'Hariri')(lang)),
          ),
        ),
        KaziCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                w.headline,
                style: sans(15.5, weight: 800, color: c.ink, height: 1.3),
              ),
              const SizedBox(height: 6),
              Text(
                (w.bio ?? '').isEmpty
                    ? const TP(
                        'Add a few words about your experience — customers '
                            'pick workers they know something about.',
                        'Ongeza maneno machache kuhusu uzoefu wako — wateja '
                            'huchagua wanaowafahamu.',
                      )(lang)
                    : w.bio!,
                style: sans(
                  13.5,
                  color: (w.bio ?? '').isEmpty ? c.ink3 : c.ink2,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.near_me_outlined, size: 16, color: c.ink3),
                  const SizedBox(width: 6),
                  Text(
                    TP(
                      'Travels up to ${(w.serviceRadiusKm ?? 10).round()} km',
                      'Husafiri hadi km ${(w.serviceRadiusKm ?? 10).round()}',
                    )(lang),
                    style: sans(13, weight: 600, color: c.ink2),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),
        SectionHeader(
          const TP('Your skills', 'Ujuzi wako')(lang),
          action: TextButton(
            key: const Key('edit-skills'),
            onPressed: _busy ? null : () => _editSkills(context, w),
            child: Text(const TP('Add or remove', 'Ongeza au ondoa')(lang)),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in w.skills)
              Container(
                padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
                decoration: BoxDecoration(
                  color: s.verified ? c.brandSoft : c.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: s.verified ? Colors.transparent : c.line,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(serviceIcon(s.slug), size: 16, color: c.brand),
                    const SizedBox(width: 6),
                    Text(
                      lang == Lang.sw ? s.nameSw : s.nameEn,
                      style: sans(13, weight: 700, color: c.ink),
                    ),
                    const SizedBox(width: 6),
                    if (s.verified)
                      Icon(Icons.verified_rounded, size: 15, color: c.brand)
                    else
                      Text(
                        const TP('Being checked', 'Inakaguliwa')(lang),
                        style: sans(11.5, weight: 700, color: c.accentInk),
                      ),
                  ],
                ),
              ),
          ],
        ),
        if (w.skills.any((s) => !s.verified)) ...[
          const SizedBox(height: 8),
          Text(
            const TP(
              'You get jobs in a new skill straight away. Customers see the '
                  'tick once KAZI has checked it.',
              'Unapata kazi za ujuzi mpya mara moja. Wateja wataona alama '
                  'baada ya KAZI kuukagua.',
            )(lang),
            style: sans(12, color: c.ink3, height: 1.45),
          ),
        ],

        const SizedBox(height: 22),
        SectionHeader(const TP('Your prices', 'Bei zako')(lang)),
        if (w.priceItems.isEmpty)
          EmptyState(
            const TP(
              'No prices set. Customers see the service base price until you '
                  'add your own.',
              'Hujaweka bei. Wateja wataona bei ya kawaida hadi uweke yako.',
            )(lang),
          )
        else
          Column(
            children: [
              for (final p in w.priceItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: KaziCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.label,
                            style: sans(14, weight: 600, color: c.ink),
                          ),
                        ),
                        Text(
                          tsh(p.amount),
                          style: sans(14.5, weight: 800, color: c.ink),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _addPrice(context, w),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(const TP('Add a price', 'Ongeza bei')(lang)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),

        const SizedBox(height: 22),
        SectionHeader(const TP('Verification', 'Uthibitisho')(lang)),
        KaziCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                w.verification == null
                    ? const TP('Not verified yet', 'Hujathibitishwa')(lang)
                    : const TP('Verified', 'Umethibitishwa')(lang),
                style: sans(14.5, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 4),
              Text(
                const TP(
                  'Verified workers are ranked higher and customers can see '
                      'the badge. An agent reviews every submission — it is '
                      'never automatic.',
                  'Waliothibitishwa hupewa nafasi ya juu na wateja huona '
                      'alama. Wakala hukagua kila ombi — si otomatiki.',
                )(lang),
                style: sans(12.5, color: c.ink2, height: 1.45),
              ),
              if (w.verification == null) ...[
                const SizedBox(height: 14),
                // A request with nothing attached is not something an agent
                // can decide, so the documents are the form rather than an
                // extra step the button used to skip.
                _VerificationForm(
                  documents: _documents,
                  busy: _busy,
                  onChanged: (next) => setState(() => _documents = next),
                  onSubmit: () => _run(() async {
                    await ref
                        .read(apiProvider)
                        .submitVerification(
                          level: 'identity_verified',
                          documentRefs: [for (final d in _documents) d.id],
                        );
                    if (mounted) setState(() => _documents = const []);
                  }),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editProfile(BuildContext context, Worker w) async {
    final lang = ref.read(langProvider);
    final headline = TextEditingController(text: w.headline);
    final bio = TextEditingController(text: w.bio ?? '');
    var radius = (w.serviceRadiusKm ?? 10).clamp(1, 50).toDouble();

    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      context: context,
      builder: (sheet) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(sheet).bottom,
        ),
        child: StatefulBuilder(
          builder: (_, setSheet) {
            final c = sheet.kazi;
            final valid = headline.text.trim().length >= 3;
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    const TP('Edit your profile', 'Hariri wasifu wako')(lang),
                    style: display(21, weight: 700, color: c.ink),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    const TP('Headline', 'Kichwa')(lang),
                    style: sans(13, weight: 700, color: c.ink),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: headline,
                    maxLength: 160,
                    onChanged: (_) => setSheet(() {}),
                    decoration: InputDecoration(
                      hintText: const TP(
                        'e.g. Gardener with my own mower',
                        'mfano Mtunza bustani mwenye mashine yake',
                      )(lang),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    const TP('About your work', 'Kuhusu kazi yako')(lang),
                    style: sans(13, weight: 700, color: c.ink),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bio,
                    maxLines: 4,
                    minLines: 3,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      hintText: const TP(
                        'Years of experience, tools you bring, areas you know',
                        'Miaka ya uzoefu, vifaa unavyoleta, maeneo unayoyajua',
                      )(lang),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          const TP('How far you travel', 'Umbali unaosafiri')(
                            lang,
                          ),
                          style: sans(13, weight: 700, color: c.ink),
                        ),
                      ),
                      Text(
                        '${radius.round()} km',
                        style: sans(14, weight: 800, color: c.brand),
                      ),
                    ],
                  ),
                  Slider.adaptive(
                    value: radius,
                    min: 1,
                    max: 50,
                    divisions: 49,
                    onChanged: (v) => setSheet(() => radius = v),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: valid
                        ? () => Navigator.of(sheet).pop(true)
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: Text(const TP('Save', 'Hifadhi')(lang)),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    if (ok == true) {
      await _run(
        () => ref
            .read(apiProvider)
            .editWorkerProfile(
              headline: headline.text.trim(),
              bio: bio.text.trim(),
              radiusKm: radius.roundToDouble(),
            ),
      );
    }
    headline.dispose();
    bio.dispose();
  }

  /// Every trade on KAZI as a chip; theirs are on. Six at most — a profile
  /// claiming every trade reads as claiming none.
  Future<void> _editSkills(BuildContext context, Worker w) async {
    final lang = ref.read(langProvider);
    final picked = {for (final s in w.skills) s.slug};
    final messenger = ScaffoldMessenger.maybeOf(context);
    List<Service> services;
    setState(() => _busy = true);
    try {
      // A load that failed earlier is asked again rather than replayed.
      if (ref.read(servicesProvider).hasError) ref.invalidate(servicesProvider);
      services = await ref.read(servicesProvider.future);
    } on ApiException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!context.mounted) return;

    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      context: context,
      builder: (sheet) => StatefulBuilder(
        builder: (_, setSheet) {
          final c = sheet.kazi;
          final added = picked.difference({for (final s in w.skills) s.slug});
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  const TP('Your skills', 'Ujuzi wako')(lang),
                  style: display(21, weight: 700, color: c.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  TP(
                    'Pick up to 6. ${picked.length} selected.',
                    'Chagua hadi 6. Umechagua ${picked.length}.',
                  )(lang),
                  style: sans(13, color: c.ink2),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final svc in services)
                          KaziChip(
                            label: svc.name(lang == Lang.sw),
                            icon: serviceIcon(svc.slug),
                            selected: picked.contains(svc.slug),
                            onTap: () => setSheet(() {
                              if (picked.contains(svc.slug)) {
                                // Always at least one.
                                if (picked.length > 1) picked.remove(svc.slug);
                              } else if (picked.length < 6) {
                                picked.add(svc.slug);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                ),
                if (added.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    const TP(
                      'New skills get you matching jobs right away and show '
                          '"being checked" until KAZI confirms them.',
                      'Ujuzi mpya unakuletea kazi mara moja na unaonyesha '
                          '"inakaguliwa" hadi KAZI iuthibitishe.',
                    )(lang),
                    style: sans(12.5, color: c.ink3, height: 1.45),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('save-skills'),
                  onPressed: () => Navigator.of(sheet).pop(true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(const TP('Save skills', 'Hifadhi ujuzi')(lang)),
                ),
              ],
            ),
          );
        },
      ),
    );

    final before = {for (final s in w.skills) s.slug};
    if (ok == true &&
        (picked.length != before.length || !picked.containsAll(before))) {
      await _run(() async {
        await ref.read(apiProvider).setSkills(picked.toList());
        // The board and its filter are built from skills.
        ref.invalidate(openJobsProvider);
      });
    }
  }

  Future<void> _addPrice(BuildContext context, Worker w) async {
    final lang = ref.read(langProvider);
    final label = TextEditingController();
    final amount = TextEditingController();
    String? slug = w.skills.isEmpty ? null : w.skills.first.slug;

    final ok = await showModalBottomSheet<bool>(
      // Over the whole app, so the tab bar never covers it.
      useRootNavigator: true,
      showDragHandle: true,
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
        ),
        child: StatefulBuilder(
          builder: (_, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                const TP('Add a price', 'Ongeza bei')(lang),
                style: display(19, weight: 700, color: context.kazi.ink),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in w.skills)
                    KaziChip(
                      label: lang == Lang.sw ? s.nameSw : s.nameEn,
                      selected: slug == s.slug,
                      onTap: () => setSheet(() => slug = s.slug),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: label,
                decoration: InputDecoration(
                  hintText: const TP('What is it for?', 'Ni ya kazi gani?')(
                    lang,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: 'TSh'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                child: Text(const TP('Save', 'Hifadhi')(lang)),
              ),
            ],
          ),
        ),
      ),
    );

    final value = int.tryParse(amount.text.trim()) ?? 0;
    if (ok == true &&
        slug != null &&
        label.text.trim().isNotEmpty &&
        value > 0) {
      await _run(
        () => ref
            .read(apiProvider)
            .addPrice(
              serviceSlug: slug!,
              label: label.text.trim(),
              amount: value,
            ),
      );
    }
    label.dispose();
    amount.dispose();
  }
}

/// Asking to be verified: pick the documents, then send them.
///
/// Shown only while there is nothing pending — the API allows one open request
/// per worker, so offering Submit again would only earn a refusal. When one is
/// already under review this shows its state instead, with what was sent, so
/// nobody has to take the platform's word that something arrived.
class _VerificationForm extends ConsumerWidget {
  const _VerificationForm({
    required this.documents,
    required this.busy,
    required this.onChanged,
    required this.onSubmit,
  });

  final List<Media> documents;
  final bool busy;
  final ValueChanged<List<Media>> onChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final pending = ref
        .watch(myVerificationsProvider)
        .valueOrNull
        ?.where((r) => r.isPending)
        .firstOrNull;

    if (pending != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.underReview(lang), style: sans(14, weight: 700, color: c.ink)),
          const SizedBox(height: 2),
          Text(
            '${S.submitted(lang)} ${shortDate(pending.submittedAt)} · '
            '${pending.documents.length} ${S.document(lang).toLowerCase()}',
            style: sans(12.5, color: c.ink2),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MediaPicker(
          kind: 'verification_document',
          value: documents,
          onChanged: onChanged,
          max: 4,
          label: S.document(lang),
          hint: S.documentsPrivate(lang),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: busy || documents.isEmpty ? null : onSubmit,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
          ),
          child: Text(S.submitForReview(lang)),
        ),
      ],
    );
  }
}
