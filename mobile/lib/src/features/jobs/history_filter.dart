import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/models.dart';

/// Which finished jobs to show. Immutable; the screen keeps one.
class HistoryFilter {
  const HistoryFilter({
    this.query = '',
    this.status = HistoryStatus.all,
    this.period = HistoryPeriod.any,
    this.service,
    this.sort = HistorySort.newest,
  });

  final String query;
  final HistoryStatus status;
  final HistoryPeriod period;
  final String? service;
  final HistorySort sort;

  /// How many filters differ from the defaults — the badge on "Clear".
  int get active =>
      (query.trim().isNotEmpty ? 1 : 0) +
      (status != HistoryStatus.all ? 1 : 0) +
      (period != HistoryPeriod.any ? 1 : 0) +
      (service != null ? 1 : 0) +
      (sort != HistorySort.newest ? 1 : 0);

  HistoryFilter copyWith({
    String? query,
    HistoryStatus? status,
    HistoryPeriod? period,
    String? service,
    bool clearService = false,
    HistorySort? sort,
  }) => HistoryFilter(
    query: query ?? this.query,
    status: status ?? this.status,
    period: period ?? this.period,
    service: clearService ? null : (service ?? this.service),
    sort: sort ?? this.sort,
  );

  /// The filter as `/jobs/history` parameters.
  Map<String, dynamic> get params => {
    if (query.trim().isNotEmpty) 'q': query.trim(),
    if (status != HistoryStatus.all) 'status': status.name,
    if (period != HistoryPeriod.any) 'period': period.name,
    'service': ?service,
    if (sort != HistorySort.newest)
      'sort': switch (sort) {
        HistorySort.newest => 'newest',
        HistorySort.oldest => 'oldest',
        HistorySort.priceHigh => 'price_high',
        HistorySort.priceLow => 'price_low',
      },
  };

  @override
  bool operator ==(Object other) =>
      other is HistoryFilter &&
      other.query == query &&
      other.status == status &&
      other.period == period &&
      other.service == service &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(query, status, period, service, sort);
}

enum HistoryStatus { all, done, cancelled, disputed }

enum HistoryPeriod { any, week, month, quarter, year }

enum HistorySort { newest, oldest, priceHigh, priceLow }

String _statusLabel(HistoryStatus s, Lang l) => switch (s) {
  HistoryStatus.all => const TP('All', 'Zote')(l),
  HistoryStatus.done => const TP('Done', 'Zimekamilika')(l),
  HistoryStatus.cancelled => const TP('Cancelled', 'Zimeghairiwa')(l),
  HistoryStatus.disputed => const TP('Disputed', 'Zina mgogoro')(l),
};

String _periodLabel(HistoryPeriod p, Lang l) => switch (p) {
  HistoryPeriod.any => const TP('Any time', 'Wakati wowote')(l),
  HistoryPeriod.week => const TP('Last 7 days', 'Siku 7 zilizopita')(l),
  HistoryPeriod.month => const TP('Last 30 days', 'Siku 30 zilizopita')(l),
  HistoryPeriod.quarter => const TP('Last 3 months', 'Miezi 3 iliyopita')(l),
  HistoryPeriod.year => const TP('This year', 'Mwaka huu')(l),
};

String _sortLabel(HistorySort s, Lang l) => switch (s) {
  HistorySort.newest => const TP('Newest first', 'Mpya kwanza')(l),
  HistorySort.oldest => const TP('Oldest first', 'Za zamani kwanza')(l),
  HistorySort.priceHigh => const TP(
    'Price: high to low',
    'Bei: juu hadi chini',
  )(l),
  HistorySort.priceLow => const TP('Price: low to high', 'Bei: chini hadi juu')(
    l,
  ),
};

/// Search, status chips with counts, and period / service / sort pickers,
/// with a one-line summary of what is showing.
class HistoryFilterBar extends StatefulWidget {
  const HistoryFilterBar({
    super.key,
    required this.page,
    required this.filter,
    required this.onChanged,
    required this.lang,
  });

  final HistoryPage page;
  final HistoryFilter filter;
  final ValueChanged<HistoryFilter> onChanged;
  final Lang lang;

  @override
  State<HistoryFilterBar> createState() => _HistoryFilterBarState();
}

class _HistoryFilterBarState extends State<HistoryFilterBar> {
  late final _search = TextEditingController(text: widget.filter.query);

  @override
  void didUpdateWidget(HistoryFilterBar old) {
    super.didUpdateWidget(old);
    // "Clear" resets the query from outside.
    if (widget.filter.query != _search.text) _search.text = widget.filter.query;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(HistoryFilter f) {
    HapticFeedback.selectionClick();
    widget.onChanged(f);
  }

  Future<T?> _pick<T>(
    String title,
    List<(T, String, IconData?)> options,
    T current,
  ) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: display(19, weight: 700, color: sheet.kazi.ink),
              ),
            ),
            for (final (value, label, icon) in options)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: icon == null ? null : Icon(icon),
                title: Text(label, style: sans(15, weight: 700)),
                trailing: value == current
                    ? Icon(Icons.check_rounded, color: sheet.kazi.brand)
                    : null,
                onTap: () => Navigator.pop(sheet, value),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final l = widget.lang;
    final f = widget.filter;
    final page = widget.page;
    final total = page.value;
    // Services that actually appear in this history, for the picker.
    final services = {
      for (final (slug, en, sw) in page.services) slug: l == Lang.sw ? sw : en,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('history-search'),
          controller: _search,
          onChanged: (q) => widget.onChanged(f.copyWith(query: q)),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: const TP(
              'Search task, worker or reference',
              'Tafuta kazi, fundi au namba',
            )(l),
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: f.query.isEmpty
                ? null
                : IconButton(
                    tooltip: const TP('Clear', 'Futa')(l),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _set(f.copyWith(query: '')),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        _EdgeRow(
          children: [
            for (final s in HistoryStatus.values)
              _Chip(
                label: '${_statusLabel(s, l)} ${page.counts[s.name] ?? 0}',
                selected: f.status == s,
                onTap: () => _set(f.copyWith(status: s)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _EdgeRow(
          children: [
            _Chip(
              label: _periodLabel(f.period, l),
              icon: Icons.calendar_today_rounded,
              selected: f.period != HistoryPeriod.any,
              dropdown: true,
              onTap: () async {
                final p = await _pick(const TP('When', 'Lini')(l), [
                  for (final p in HistoryPeriod.values)
                    (p, _periodLabel(p, l), null),
                ], f.period);
                if (p != null) _set(f.copyWith(period: p));
              },
            ),
            if (services.length > 1)
              _Chip(
                label: f.service == null
                    ? const TP('All services', 'Huduma zote')(l)
                    : services[f.service] ?? '',
                icon: f.service == null
                    ? Icons.category_outlined
                    : serviceIcon(f.service!),
                selected: f.service != null,
                dropdown: true,
                onTap: () async {
                  final picked =
                      await _pick<String>(const TP('Service', 'Huduma')(l), [
                        (
                          '',
                          const TP('All services', 'Huduma zote')(l),
                          Icons.category_outlined,
                        ),
                        for (final MapEntry(key: slug, value: name)
                            in services.entries)
                          (slug, name, serviceIcon(slug)),
                      ], f.service ?? '');
                  if (picked == null) return;
                  _set(
                    picked.isEmpty
                        ? f.copyWith(clearService: true)
                        : f.copyWith(service: picked),
                  );
                },
              ),
            _Chip(
              label: _sortLabel(f.sort, l),
              icon: Icons.swap_vert_rounded,
              selected: f.sort != HistorySort.newest,
              dropdown: true,
              onTap: () async {
                final s = await _pick(const TP('Sort by', 'Panga kwa')(l), [
                  for (final s in HistorySort.values)
                    (s, _sortLabel(s, l), null),
                ], f.sort);
                if (s != null) _set(f.copyWith(sort: s));
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  TP(
                    '${page.total} ${page.total == 1 ? 'job' : 'jobs'}',
                    'Kazi ${page.total}',
                  )(l),
                  if (total > 0) tsh(total),
                ].join(' · '),
                style: sans(13, weight: 700, color: c.ink2),
              ),
            ),
            if (f.active > 0)
              TextButton(
                key: const Key('history-clear'),
                onPressed: () => _set(const HistoryFilter()),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(TP('Clear (${f.active})', 'Futa (${f.active})')(l)),
              ),
          ],
        ),
      ],
    );
  }
}

/// A chip row that scrolls to the screen's edge rather than the page margin.
class _EdgeRow extends StatelessWidget {
  const _EdgeRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: LayoutBuilder(
      builder: (context, box) => OverflowBox(
        minWidth: box.maxWidth + 40,
        maxWidth: box.maxWidth + 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => children[i],
        ),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.dropdown = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final fg = selected ? c.brandInk : c.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.brand : c.surface,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? c.brand : c.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                ],
                Text(label, style: sans(13, weight: 700, color: fg)),
                if (dropdown) ...[
                  const SizedBox(width: 2),
                  Icon(Icons.expand_more_rounded, size: 18, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
