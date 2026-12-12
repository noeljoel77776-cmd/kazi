import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// Everything KAZI has told this person, newest first, grouped by day.
///
/// It used to be five rows at the bottom of Account with no times, no way to
/// tell read from unread, and nothing to tap. Here each alert says what kind of
/// news it is at a glance, how long ago it came, and opens the job it is about.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Read on this device before the server confirmed it, so a tapped row
  /// loses its unread mark at once.
  final _readHere = <String>{};
  bool _allRead = false;

  /// Which kind of news is showing: all, unread, or one kind.
  String _show = 'all';

  @override
  void initState() {
    super.initState();
    // Opening the panel is seeing it: the bell's count clears now, the way
    // ride-hailing apps do, while the rows keep their "new" mark for this
    // visit so the person can still tell what arrived since last time.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        // The list first, so it arrives with its unread marks intact.
        await ref.read(notificationsProvider.future);
        await ref.read(apiProvider).markAllNotificationsRead();
        ref.invalidate(unreadNotificationsProvider);
      } on ApiException {
        /* the badge stays; nothing on screen depends on it */
      }
    });
  }

  Future<void> _open(AppNotification n) async {
    HapticFeedback.selectionClick();
    if (n.unread) {
      setState(() => _readHere.add(n.id));
      // Fire and forget: a missed mark is fixed by the next "mark all".
      ref.read(apiProvider).markNotificationRead(n.id).then((_) {
        ref.invalidate(unreadNotificationsProvider);
      }, onError: (_) {});
    }
    final job = n.jobId;
    if (job != null && mounted) context.push('/jobs/$job');
  }

  Future<void> _markAll() async {
    HapticFeedback.lightImpact();
    setState(() => _allRead = true);
    try {
      await ref.read(apiProvider).markAllNotificationsRead();
    } on ApiException {
      if (mounted) setState(() => _allRead = false);
    }
    ref
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(notificationsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final async = ref.watch(notificationsProvider);
    final rows = async.valueOrNull ?? const <AppNotification>[];
    bool unread(AppNotification n) =>
        n.unread && !_allRead && !_readHere.contains(n.id);
    final unreadCount = rows.where(unread).length;
    bool kindOf(AppNotification n, String k) => switch (k) {
      'jobs' => const {
        'job',
        'hire_request',
        'bid_invite',
        'progress',
      }.contains(n.kind),
      'offers' => n.kind == 'price',
      'money' => n.kind == 'money',
      'messages' => n.kind == 'message',
      _ => true,
    };
    final filters = <(String, String)>[
      ('all', const TP('All', 'Zote')(lang)),
      ('unread', const TP('Unread', 'Hazijasomwa')(lang)),
      ('jobs', const TP('Jobs', 'Kazi')(lang)),
      ('offers', const TP('Offers', 'Bei')(lang)),
      ('money', const TP('Money', 'Pesa')(lang)),
      ('messages', const TP('Messages', 'Ujumbe')(lang)),
    ];
    int countOf(String k) =>
        k == 'unread' ? unreadCount : rows.where((n) => kindOf(n, k)).length;
    final visible = [
      for (final n in rows)
        if (_show == 'unread' ? unread(n) : kindOf(n, _show)) n,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(S.notifications(lang)),
        actions: [
          if (unreadCount > 0)
            TextButton(
              onPressed: _markAll,
              child: Text(const TP('Mark all read', 'Zote zimesomwa')(lang)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref
            ..invalidate(notificationsProvider)
            ..invalidate(unreadNotificationsProvider);
          await ref.read(notificationsProvider.future);
        },
        child: async.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(20),
            children: const [
              LoadingBlock(height: 72),
              SizedBox(height: 10),
              LoadingBlock(height: 72),
              SizedBox(height: 10),
              LoadingBlock(height: 72),
            ],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorNote(
                '$e',
                onRetry: () => ref.invalidate(notificationsProvider),
              ),
            ],
          ),
          data: (_) => rows.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(20, 80, 20, 20),
                  children: [_Empty(lang: lang)],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: [
                    // Kinds with nothing in them are left out: a filter
                    // that can only ever show an empty list is noise.
                    SizedBox(
                      height: 40,
                      child: LayoutBuilder(
                        builder: (context, box) => OverflowBox(
                          minWidth: box.maxWidth + 40,
                          maxWidth: box.maxWidth + 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            children: [
                              for (final (k, label) in filters)
                                if (k == 'all' || countOf(k) > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: KaziChip(
                                      label: k == 'all'
                                          ? label
                                          : '$label ${countOf(k)}',
                                      selected: _show == k,
                                      onTap: () => setState(() => _show = k),
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 40),
                        child: Text(
                          const TP(
                            'Nothing here with this filter.',
                            'Hakuna kitu kwa kichujio hiki.',
                          )(lang),
                          textAlign: TextAlign.center,
                          style: sans(14, color: c.ink3),
                        ),
                      ),
                    if (unreadCount > 0 && _show == 'all')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          TP('$unreadCount new', '$unreadCount mpya')(lang),
                          style: sans(13, weight: 700, color: c.brand),
                        ),
                      ),
                    for (final (label, group) in _byDay(visible, lang)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                        child: Text(
                          label.toUpperCase(),
                          style: sans(
                            11.5,
                            weight: 800,
                            color: c.ink3,
                          ).copyWith(letterSpacing: 0.8),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(KaziRadius.card),
                          border: Border.all(color: c.line),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(KaziRadius.card),
                          child: Column(
                            children: [
                              for (final (i, n) in group.indexed) ...[
                                if (i > 0)
                                  Divider(height: 1, indent: 72, color: c.line),
                                _Row(
                                  note: n,
                                  unread: unread(n),
                                  lang: lang,
                                  onTap: () => _open(n),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (ref.read(notificationsProvider.notifier).hasMore)
                      _LoadMore(
                        onShown: () =>
                            ref.read(notificationsProvider.notifier).loadMore(),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Today / Yesterday / This week / Earlier, in that order, empties dropped.
  List<(String, List<AppNotification>)> _byDay(
    List<AppNotification> rows,
    Lang lang,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final buckets = <String, List<AppNotification>>{
      const TP('Today', 'Leo')(lang): [],
      const TP('Yesterday', 'Jana')(lang): [],
      const TP('This week', 'Wiki hii')(lang): [],
      const TP('Earlier', 'Awali')(lang): [],
    };
    final keys = buckets.keys.toList();
    for (final n in rows) {
      final at = n.createdAt?.toLocal();
      final day = at == null ? today : DateTime(at.year, at.month, at.day);
      final ago = today.difference(day).inDays;
      final key = ago <= 0
          ? keys[0]
          : ago == 1
          ? keys[1]
          : ago < 7
          ? keys[2]
          : keys[3];
      buckets[key]!.add(n);
    }
    return [
      for (final e in buckets.entries)
        if (e.value.isNotEmpty) (e.key, e.value),
    ];
  }
}

/// Icon and colour by kind of news, so the list can be scanned without
/// reading: green money, red trouble, amber prices, brand for the job itself.
(IconData, Color, Color) _look(String kind, KaziColors c) => switch (kind) {
  'money' => (Icons.payments_rounded, c.success, c.successSoft),
  'problem' => (Icons.error_outline_rounded, c.danger, c.dangerSoft),
  'price' => (Icons.local_offer_rounded, c.accentInk, c.accentSoft),
  'message' => (Icons.chat_bubble_rounded, c.brand, c.brandSoft),
  'trust' => (Icons.verified_rounded, c.success, c.successSoft),
  'progress' => (Icons.directions_walk_rounded, c.brand, c.brandSoft),
  'hire_request' || 'job' => (Icons.bolt_rounded, c.brand, c.brandSoft),
  // A job nearby asking for prices: work on offer.
  'bid_invite' => (Icons.work_outline_rounded, c.brand, c.brandSoft),
  'announcement' ||
  'admin_message' => (Icons.campaign_rounded, c.ink, c.surface2),
  _ => (Icons.notifications_rounded, c.ink2, c.surface2),
};

class _Row extends StatelessWidget {
  const _Row({
    required this.note,
    required this.unread,
    required this.lang,
    required this.onTap,
  });
  final AppNotification note;
  final bool unread;
  final Lang lang;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final (icon, fg, bg) = _look(note.kind, c);
    return Material(
      // Unread shows in the dot, the weight and the time — a tinted row
      // swallowed the tinted icon circles.
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, size: 21, color: fg),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            note.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sans(
                              14.5,
                              weight: unread ? 800 : 600,
                              color: c.ink,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _ago(note.createdAt, lang),
                          style: sans(
                            12,
                            weight: unread ? 700 : 500,
                            color: unread ? c.brand : c.ink3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      note.body,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: sans(13, color: c.ink2, height: 1.45),
                    ),
                    if (note.jobId != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        const TP('Open job', 'Fungua kazi')(lang),
                        style: sans(12.5, weight: 700, color: c.brand),
                      ),
                    ],
                  ],
                ),
              ),
              // The unread dot, where the eye ends the row.
              AnimatedOpacity(
                opacity: unread ? 1 : 0,
                duration: KaziMotion.base,
                child: Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.only(left: 10, top: 6),
                  decoration: BoxDecoration(
                    color: c.brand,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "now", "5m", "3h", "Yesterday", "Mon", "12 Sep" — short enough to sit
  /// beside a title without wrapping it.
  static String _ago(DateTime? at, Lang lang) {
    if (at == null) return '';
    final local = at.toLocal();
    final d = DateTime.now().difference(local);
    if (d.inMinutes < 1) return const TP('now', 'sasa')(lang);
    if (d.inMinutes < 60) {
      return '${d.inMinutes}${lang == Lang.sw ? 'dk' : 'm'}';
    }
    if (d.inHours < 24) return '${d.inHours}${lang == Lang.sw ? 'sa' : 'h'}';
    if (d.inDays == 1) return const TP('Yesterday', 'Jana')(lang);
    const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const sw = ['Jtt', 'Jnn', 'Jtn', 'Alh', 'Ijm', 'Jmm', 'Jpl'];
    if (d.inDays < 7) {
      return (lang == Lang.sw ? sw : en)[local.weekday - 1];
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${local.day} ${months[local.month - 1]}';
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.lang});
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Column(
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
          child: Icon(
            Icons.notifications_none_rounded,
            size: 40,
            color: c.brand,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          const TP("You're all caught up", 'Hakuna jipya')(lang),
          style: display(20, weight: 700, color: c.ink),
        ),
        const SizedBox(height: 6),
        Text(
          const TP(
            'Job requests, offers, payments and messages show up here.',
            'Maombi ya kazi, bei, malipo na ujumbe vitaonekana hapa.',
          )(lang),
          textAlign: TextAlign.center,
          style: sans(13.5, color: c.ink2, height: 1.5),
        ),
      ],
    );
  }
}

/// The bell in the header, with the unread count on it.
class NotificationBellButton extends ConsumerWidget {
  const NotificationBellButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final unread = ref.watch(unreadNotificationsProvider).valueOrNull ?? 0;
    return IconButton(
      key: const Key('notification-bell'),
      tooltip: S.notifications(lang),
      onPressed: () {
        ref.invalidate(notificationsProvider);
        context.push('/notifications');
      },
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 9 ? '9+' : '$unread'),
        child: Icon(
          unread > 0
              ? Icons.notifications_rounded
              : Icons.notifications_none_rounded,
          size: 26,
        ),
      ),
    );
  }
}


/// The spinner at the foot of the list. A list builds it only when it
/// scrolls near view, which is the moment to fetch the next page.
class _LoadMore extends StatelessWidget {
  const _LoadMore({required this.onShown});

  final VoidCallback onShown;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => onShown());
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator.adaptive(strokeWidth: 2.4),
        ),
      ),
    );
  }
}
