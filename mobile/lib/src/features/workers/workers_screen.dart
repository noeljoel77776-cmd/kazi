import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/kazi_map.dart';
import 'work_map_screen.dart';
import 'worker_row.dart';

/// What the customer is narrowing the directory by.
typedef WorkerFilter = ({
  String? service,
  String query,
  bool verifiedOnly,
  bool availableNow,
  double minRating,
  double? maxKm,
  String sort,
});

const WorkerFilter _noFilter = (
  service: null,
  query: '',
  verifiedOnly: false,
  availableNow: false,
  minRating: 0,
  maxKm: null,
  sort: 'nearest',
);

/// The directory for a filter, searched around where the customer is.
final _filteredWorkersProvider = FutureProvider.autoDispose
    .family<List<Worker>, WorkerFilter>((ref, f) async {
      final here = await ref.watch(customerLocationProvider.future);
      return ref
          .watch(apiProvider)
          .workers(
            lat: here.coords.lat,
            lng: here.coords.lng,
            service: f.service,
            verifiedOnly: f.verifiedOnly,
            query: f.query,
            availableNow: f.availableNow,
            minRating: f.minRating,
            maxKm: f.maxKm,
            sort: f.sort,
          );
    });

const _sorts = [
  ('nearest', TP('Nearest', 'Karibu zaidi'), Icons.near_me_rounded),
  ('rating', TP('Top rated', 'Wenye nyota zaidi'), Icons.star_rounded),
  ('price', TP('Lowest price', 'Bei ya chini'), Icons.sell_rounded),
  (
    'jobs',
    TP('Most jobs done', 'Kazi nyingi zaidi'),
    Icons.workspace_premium_rounded,
  ),
];

const _distances = <double?>[null, 2, 5, 10];

class WorkersScreen extends ConsumerStatefulWidget {
  const WorkersScreen({super.key});

  @override
  ConsumerState<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends ConsumerState<WorkersScreen> {
  WorkerFilter _f = _noFilter;
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _set(WorkerFilter f) => setState(() => _f = f);

  WorkerFilter _with({
    Object? service = _keep,
    String? query,
    bool? verifiedOnly,
    bool? availableNow,
    double? minRating,
    Object? maxKm = _keep,
    String? sort,
  }) => (
    service: identical(service, _keep) ? _f.service : service as String?,
    query: query ?? _f.query,
    verifiedOnly: verifiedOnly ?? _f.verifiedOnly,
    availableNow: availableNow ?? _f.availableNow,
    minRating: minRating ?? _f.minRating,
    maxKm: identical(maxKm, _keep) ? _f.maxKm : maxKm as double?,
    sort: sort ?? _f.sort,
  );

  /// Filters switched on, for the "Clear" control. Sort is an order, not a
  /// filter, so it does not count.
  int get _active => [
    _f.service != null,
    _f.query.isNotEmpty,
    _f.verifiedOnly,
    _f.availableNow,
    _f.minRating > 0,
    _f.maxKm != null,
  ].where((on) => on).length;

  void _typed(String text) {
    setState(() {}); // the clear button follows the text
    _debounce?.cancel();
    // Search once they pause, not on every letter.
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _set(_with(query: text.trim())),
    );
  }

  Future<void> _pickSort(Lang lang) async {
    final chosen = await showModalBottomSheet<String>(
      // Over the whole app, so the tab bar never covers it.
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  const TP('Sort by', 'Panga kwa')(lang),
                  style: display(19, weight: 700),
                ),
              ),
            ),
            for (final (key, label, icon) in _sorts)
              ListTile(
                // Same 20dp edge as the sheet's heading above.
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Icon(icon),
                title: Text(label(lang), style: sans(15, weight: 700)),
                trailing: _f.sort == key
                    ? Icon(Icons.check_rounded, color: sheet.kazi.brand)
                    : null,
                onTap: () => Navigator.pop(sheet, key),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null) _set(_with(sort: chosen));
  }

  @override
  Widget build(BuildContext context) {
    // A worker sees other workers only as dots on a map, never as a list
    // of people to compare themselves with.
    if (ref.watch(sessionProvider).user?.isWorker ?? false) {
      return const WorkMapScreen();
    }
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final services =
        ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final workers = ref.watch(_filteredWorkersProvider(_f));
    final rows = workers.valueOrNull ?? const <Worker>[];
    final sortLabel = _sorts.firstWhere((s) => s.$1 == _f.sort).$2(lang);
    final kmLabel = _f.maxKm == null
        ? const TP('Any distance', 'Umbali wowote')(lang)
        : TP(
            'Within ${_f.maxKm!.toStringAsFixed(0)} km',
            'Ndani ya km ${_f.maxKm!.toStringAsFixed(0)}',
          )(lang);

    return Scaffold(
      appBar: AppBar(title: Text(S.workers(lang))),
      body: SafeArea(
        // The tab bar is translucent and content scrolls under it; the
        // list adds its height to its own bottom padding instead.
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: TextField(
                  key: const Key('worker-search'),
                  controller: _search,
                  onChanged: _typed,
                  textInputAction: TextInputAction.search,
                  style: sans(15, color: c.ink),
                  decoration: InputDecoration(
                    hintText: const TP(
                      'Search by name or skill',
                      'Tafuta kwa jina au ujuzi',
                    )(lang),
                    prefixIcon: Icon(Icons.search_rounded, color: c.ink3),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: const TP('Clear search', 'Futa utafutaji')(
                              lang,
                            ),
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _search.clear();
                              _set(_with(query: ''));
                            },
                          ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ),
            // What kind of work.
            SliverToBoxAdapter(
              child: _ChipRow(
                children: [
                  KaziChip(
                    label: S.all(lang),
                    selected: _f.service == null,
                    onTap: () => _set(_with(service: null)),
                  ),
                  for (final s in services)
                    KaziChip(
                      label: s.name(lang == Lang.sw),
                      selected: _f.service == s.slug,
                      onTap: () => _set(_with(service: s.slug)),
                    ),
                ],
              ),
            ),
            // How to narrow and order it. Each is one tap; the two with more
            // than two settings open a short choice.
            SliverToBoxAdapter(
              child: _ChipRow(
                children: [
                  KaziChip(
                    key: const Key('worker-sort'),
                    label: sortLabel,
                    icon: Icons.swap_vert_rounded,
                    selected: _f.sort != 'nearest',
                    onTap: () => _pickSort(lang),
                  ),
                  KaziChip(
                    label: const TP('Available now', 'Wapo sasa')(lang),
                    icon: Icons.bolt_rounded,
                    selected: _f.availableNow,
                    onTap: () => _set(_with(availableNow: !_f.availableNow)),
                  ),
                  KaziChip(
                    label: S.verifiedOnly(lang),
                    icon: Icons.verified_outlined,
                    selected: _f.verifiedOnly,
                    onTap: () => _set(_with(verifiedOnly: !_f.verifiedOnly)),
                  ),
                  KaziChip(
                    label: const TP('4★ & up', 'Nyota 4+')(lang),
                    icon: Icons.star_outline_rounded,
                    selected: _f.minRating > 0,
                    onTap: () =>
                        _set(_with(minRating: _f.minRating > 0 ? 0 : 4)),
                  ),
                  KaziChip(
                    label: kmLabel,
                    icon: Icons.place_outlined,
                    selected: _f.maxKm != null,
                    // Cycles Any → 2 → 5 → 10 → Any: four settings, no sheet.
                    onTap: () {
                      final i = _distances.indexOf(_f.maxKm);
                      _set(
                        _with(maxKm: _distances[(i + 1) % _distances.length]),
                      );
                    },
                  ),
                ],
              ),
            ),
            // How many, in what order, and a way back to everything.
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        workers.isLoading && rows.isEmpty
                            ? const TP('Searching…', 'Inatafuta…')(lang)
                            : TP(
                                '${rows.length} ${rows.length == 1 ? 'worker' : 'workers'} · ${sortLabel.toLowerCase()}',
                                'Wafanyakazi ${rows.length} · ${sortLabel.toLowerCase()}',
                              )(lang),
                        style: sans(13, weight: 700, color: c.ink2),
                      ),
                    ),
                    if (_active > 0)
                      TextButton(
                        key: const Key('worker-clear'),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          _search.clear();
                          _set((
                            service: null,
                            query: '',
                            verifiedOnly: false,
                            availableNow: false,
                            minRating: 0,
                            maxKm: null,
                            sort: _f.sort,
                          ));
                        },
                        child: Text(
                          TP('Clear ($_active)', 'Futa ($_active)')(lang),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Where they are, above who they are: the same workers as pins.
            if (rows.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Builder(
                    builder: (context) {
                      final here = ref
                          .watch(customerLocationProvider)
                          .valueOrNull;
                      final centre = here != null
                          ? LatLng(here.coords.lat, here.coords.lng)
                          : const LatLng(-6.7719, 39.2652);
                      return KaziMap(
                        key: const Key('workers-map'),
                        home: centre,
                        height: 200,
                        workers: rows,
                        onWorkerTap: (w) => context.push('/workers/${w.id}'),
                      );
                    },
                  ),
                ),
              ),
            workers.when(
              loading: () => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: LoadingBlock(),
                ),
              ),
              error: (e, __) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: ErrorNote('$e'),
                ),
              ),
              data: (list) => list.isEmpty
                  ? SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: EmptyState(
                          const TP(
                            'No workers match. Try a wider distance or fewer filters.',
                            'Hakuna wanaolingana. Jaribu umbali mkubwa zaidi au vichujio vichache.',
                          )(lang),
                        ),
                      ),
                    )
                  : SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        0,
                        20,
                        24 + context.navClearance,
                      ),
                      sliver: SliverList.separated(
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => KaziReveal(
                          index: i,
                          child: WorkerTile(worker: list[i]),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sentinel for "leave this field as it is" in [_WorkersScreenState._with],
/// where null is itself a meaningful value (no service, any distance).
const _keep = Object();

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: children.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (_, i) => Center(child: children[i]),
    ),
  );
}
